package mx.neology.parking.observability;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import jakarta.servlet.FilterChain;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import org.slf4j.MDC;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;

class RequestIdFilterTest {

    private final RequestIdFilter filter = new RequestIdFilter();

    @Test
    void propagaUnIdValidoAlMdcYALaRespuesta() throws Exception {
        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/neo/residentes/pagos");
        request.addHeader(RequestIdFilter.HEADER, "abc123def456");
        MockHttpServletResponse response = new MockHttpServletResponse();
        AtomicReference<String> enCadena = new AtomicReference<>();

        filter.doFilter(request, response, (req, res) -> enCadena.set(MDC.get(RequestIdFilter.MDC_KEY)));

        assertThat(enCadena.get()).isEqualTo("abc123def456");
        assertThat(response.getHeader(RequestIdFilter.HEADER)).isEqualTo("abc123def456");
        assertThat(MDC.get(RequestIdFilter.MDC_KEY)).isNull();
    }

    @Test
    void reemplazaUnIdInvalidoPorUnUuid() throws Exception {
        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/neo/vehiculos");
        request.addHeader(RequestIdFilter.HEADER, "id con espacios\r\ninyectado");
        MockHttpServletResponse response = new MockHttpServletResponse();

        filter.doFilter(request, response, (req, res) -> { });

        assertThat(response.getHeader(RequestIdFilter.HEADER))
                .matches("[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}");
    }

    @Test
    void generaUnIdSiNoLlegaCabecera() throws Exception {
        MockHttpServletResponse response = new MockHttpServletResponse();

        filter.doFilter(new MockHttpServletRequest("GET", "/actuator/health"), response, (req, res) -> { });

        assertThat(response.getHeader(RequestIdFilter.HEADER)).hasSize(36);
    }

    @Test
    void limpiaElMdcYRelanzaLaExcepcion() {
        MockHttpServletRequest request = new MockHttpServletRequest("POST", "/neo/estancias/entrada");
        FilterChain falla = (req, res) -> {
            throw new IllegalStateException("fallo simulado");
        };

        assertThatThrownBy(() -> filter.doFilter(request, new MockHttpServletResponse(), falla))
                .isInstanceOf(IllegalStateException.class);
        assertThat(MDC.get(RequestIdFilter.MDC_KEY)).isNull();
    }
}
