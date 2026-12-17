"""ClaimDesk: the claims app used through Project 1.

A small FastAPI service in front of Postgres. It grows a little every day;
on Day 1 it only stores and lists claims.
"""

import os
import socket
from contextlib import asynccontextmanager
from decimal import Decimal
from typing import Literal

from fastapi import FastAPI, HTTPException, Response
from pydantic import BaseModel, Field

from app.db import db_is_reachable, get_conn, init_db
from app.settings import settings

ClaimType = Literal["motor", "health", "property", "travel"]


class ClaimIn(BaseModel):
    policy_number: str = Field(min_length=3, examples=["MM-POL-10234"])
    customer_name: str = Field(min_length=1, examples=["Priya Nair"])
    claim_type: ClaimType
    amount: Decimal = Field(gt=0, examples=["45000.00"])
    description: str = ""


class Claim(ClaimIn):
    id: int
    status: str


@asynccontextmanager
async def lifespan(app: FastAPI):
    init_db()
    yield


app = FastAPI(title="ClaimDesk", lifespan=lifespan)


@app.get("/health")
def health():
    """Is the process alive? Used by Docker and, from Day 3, by Kubernetes."""
    return {"status": "ok"}


@app.get("/ready")
def ready(response: Response):
    """Can the app serve requests? It needs the database for that."""
    if db_is_reachable():
        return {"status": "ready"}
    response.status_code = 503
    return {"status": "database unreachable"}


@app.get("/info")
def info():
    """Shows which copy of the app answered. Useful once there are several pods."""
    return {"env": settings.app_env, "host": socket.gethostname(), "pid": os.getpid()}


@app.post("/claims", response_model=Claim, status_code=201)
def create_claim(claim: ClaimIn):
    with get_conn() as conn:
        row = conn.execute(
            """INSERT INTO claims (policy_number, customer_name, claim_type, amount, description)
               VALUES (%s, %s, %s, %s, %s) RETURNING *""",
            (claim.policy_number, claim.customer_name, claim.claim_type, claim.amount, claim.description),
        ).fetchone()
    return row


@app.get("/claims", response_model=list[Claim])
def list_claims(limit: int = 50):
    with get_conn() as conn:
        rows = conn.execute("SELECT * FROM claims ORDER BY id DESC LIMIT %s", (limit,)).fetchall()
    # v2: the claim description is displayed in lowercase. The database keeps
    # the original text; this is a presentation rule of the v2 image only.
    return [{**row, "description": row["description"].lower()} for row in rows]


@app.get("/claims/{claim_id}", response_model=Claim)
def get_claim(claim_id: int):
    with get_conn() as conn:
        row = conn.execute("SELECT * FROM claims WHERE id = %s", (claim_id,)).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Claim not found")
    return row


@app.post("/admin/crash", include_in_schema=False)
def crash():
    """Demo only: stops the process so the class can watch it being restarted."""
    if not settings.enable_crash_endpoint:
        raise HTTPException(status_code=404)
    os._exit(1)
