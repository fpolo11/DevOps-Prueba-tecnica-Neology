FROM maven:3.9.9-eclipse-temurin-17@sha256:f58d59b6273e785ac0a4477f6e9b5ba1d7731c75b906c0f7b34076f1851318cc AS build

WORKDIR /workspace
COPY pom.xml ./
RUN mvn --batch-mode dependency:go-offline
COPY src ./src
RUN mvn --batch-mode clean package -DskipTests

FROM eclipse-temurin:17-jre-alpine@sha256:2b4113ae80e31f103b284dd3bc3e008add670cf8555417b5b289fa1128f2f0a3

RUN addgroup -g 10001 appgroup \
    && adduser -D -H -u 10001 -G appgroup -h /app -s /sbin/nologin appuser

WORKDIR /app
COPY --from=build  /workspace/target/*.jar /app/app.jar

# Sin configuración de BD la imagen falla al arrancar en lugar de usar H2 en memoria.
ENV SPRING_PROFILES_ACTIVE=postgres

USER 10001:10001
EXPOSE 8080

# Con raíz de solo lectura: Fargate copia a este volumen los permisos 1777 de la imagen.
VOLUME ["/tmp"]

ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75.0", "-jar", "/app/app.jar"]

