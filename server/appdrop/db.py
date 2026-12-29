from datetime import UTC, datetime

from sqlalchemy import BigInteger, DateTime, ForeignKey, create_engine
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, relationship, sessionmaker

from .config import settings

engine = create_engine(settings.database_url, pool_pre_ping=True)
SessionLocal = sessionmaker(engine, expire_on_commit=False)


def now() -> datetime:
    return datetime.now(UTC)


class Base(DeclarativeBase):
    type_annotation_map = {datetime: DateTime(timezone=True)}


class Agent(Base):
    __tablename__ = "agents"
    id: Mapped[int] = mapped_column(primary_key=True)
    name: Mapped[str]
    token_hash: Mapped[str] = mapped_column(unique=True)
    created_at: Mapped[datetime] = mapped_column(default=now)
    last_used_at: Mapped[datetime | None]
    revoked_at: Mapped[datetime | None]


class Device(Base):
    __tablename__ = "devices"
    id: Mapped[int] = mapped_column(primary_key=True)
    name: Mapped[str]
    sdk: Mapped[int]
    token_hash: Mapped[str] = mapped_column(unique=True)
    fcm_token: Mapped[str | None]
    created_at: Mapped[datetime] = mapped_column(default=now)
    last_seen_at: Mapped[datetime | None]
    revoked_at: Mapped[datetime | None]


class PairingCode(Base):
    __tablename__ = "pairing_codes"
    code_hash: Mapped[str] = mapped_column(primary_key=True)
    expires_at: Mapped[datetime]


class UploadTicket(Base):
    """Single-use upload URL that an MCP client can hand to curl."""

    __tablename__ = "upload_tickets"
    ticket_hash: Mapped[str] = mapped_column(primary_key=True)
    agent_id: Mapped[int] = mapped_column(ForeignKey("agents.id"))
    note: Mapped[str]
    expires_at: Mapped[datetime]


# pending -> installing -> installed | failed; pending -> rejected | superseded | failed
OPEN_STATUSES = ("pending", "installing")
FINAL_STATUSES = ("installed", "rejected", "failed", "superseded")


class Release(Base):
    __tablename__ = "releases"
    id: Mapped[int] = mapped_column(primary_key=True)
    agent_id: Mapped[int] = mapped_column(ForeignKey("agents.id"))
    agent: Mapped[Agent] = relationship()
    package_name: Mapped[str] = mapped_column(index=True)
    label: Mapped[str]
    version_name: Mapped[str]
    version_code: Mapped[int] = mapped_column(BigInteger)
    min_sdk: Mapped[int]
    target_sdk: Mapped[int]
    permissions: Mapped[list[str]] = mapped_column(JSONB)
    cert_sha256: Mapped[str]
    sha256: Mapped[str]
    size: Mapped[int] = mapped_column(BigInteger)
    note: Mapped[str]
    status: Mapped[str] = mapped_column(default="pending", index=True)
    error_code: Mapped[str | None]
    error: Mapped[str | None]
    created_at: Mapped[datetime] = mapped_column(default=now)
    updated_at: Mapped[datetime] = mapped_column(default=now, onupdate=now)
