FROM python:3.13-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 DATA_DIR=/data
WORKDIR /app
COPY . .
RUN pip install --no-cache-dir --require-hashes -r requirements.txt
RUN useradd --system --no-create-home blog && mkdir /data && chown blog /data
USER blog
EXPOSE 8000
ENTRYPOINT ["/app/docker-entrypoint.sh"]
