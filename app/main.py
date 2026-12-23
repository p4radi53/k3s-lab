"""Demo app for k3s-lab: a tiny FastAPI service."""

import os
import socket

from fastapi import FastAPI

VERSION = os.getenv("APP_VERSION", "dev")

app = FastAPI(title="k3s-lab demo", version=VERSION)


@app.get("/")
def root() -> dict[str, str]:
    return {"message": "hello from k3s-lab", "version": VERSION, "pod": socket.gethostname()}


@app.get("/healthz")
def healthz() -> dict[str, str]:
    return {"status": "ok"}
