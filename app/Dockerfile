# STAND-IN for the black-box app. Matches the contract only: :8080 /healthz /readyz /metrics, Redis-queue worker mode.
# FAIL_RATE env makes a deliberately bad release for the auto-rollback demo.
FROM python:3.12-slim
RUN pip install --no-cache-dir redis==5.0.8
COPY standin.py /standin.py
USER 65532
ENTRYPOINT ["python", "/standin.py"]
