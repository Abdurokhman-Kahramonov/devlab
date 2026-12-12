# The shop image from lab 3.2.
FROM eclipse-temurin:21-jre-noble
RUN useradd --system --no-create-home shop
WORKDIR /app
COPY shop.jar /app/shop.jar
USER shop
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/shop.jar"]
