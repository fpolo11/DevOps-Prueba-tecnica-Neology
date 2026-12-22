package mx.neology.parking.observability;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.util.UUID;
import java.util.regex.Pattern;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.slf4j.MDC;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;
import org.springframework.web.servlet.HandlerMapping;

/**
 * Correlación de peticiones: toma el X-Request-Id que envía nginx (o genera uno), lo deja en el
 * MDC para que aparezca en cada línea de log y lo devuelve en la respuesta. Registra una línea por
 * petición a la API con la plantilla de la ruta (nunca la placa ni la query string).
 */
@Component
@Order(Ordered.HIGHEST_PRECEDENCE)
public class RequestIdFilter extends OncePerRequestFilter {

    public static final String HEADER = "X-Request-Id";
    public static final String MDC_KEY = "requestId";

    private static final Pattern VALID_ID = Pattern.compile("^[A-Za-z0-9._-]{8,64}$");
    private static final Logger log = LoggerFactory.getLogger(RequestIdFilter.class);

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response,
            FilterChain chain) throws ServletException, IOException {
        String requestId = resolve(request.getHeader(HEADER));
        boolean api = request.getRequestURI().startsWith("/neo/");
        long start = System.nanoTime();
        MDC.put(MDC_KEY, requestId);
        response.setHeader(HEADER, requestId);
        try {
            chain.doFilter(request, response);
            if (api) {
                log.info("{} {} {} {}ms", request.getMethod(), route(request), response.getStatus(),
                        elapsedMillis(start));
            }
        } catch (IOException | ServletException | RuntimeException e) {
            // Tomcat registra la traza después de que se limpia el MDC: aquí queda el requestId.
            if (api) {
                log.error("{} {} 500 {}ms excepción no manejada: {}", request.getMethod(),
                        route(request), elapsedMillis(start), e.toString());
            }
            throw e;
        } finally {
            MDC.remove(MDC_KEY);
        }
    }

    static String resolve(String header) {
        if (header != null && VALID_ID.matcher(header).matches()) {
            return header;
        }
        return UUID.randomUUID().toString();
    }

    private static String route(HttpServletRequest request) {
        Object pattern = request.getAttribute(HandlerMapping.BEST_MATCHING_PATTERN_ATTRIBUTE);
        return pattern != null ? pattern.toString() : request.getRequestURI();
    }

    private static long elapsedMillis(long start) {
        return (System.nanoTime() - start) / 1_000_000;
    }
}
