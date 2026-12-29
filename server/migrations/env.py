from alembic import context

from appdrop.db import Base, engine

if context.is_offline_mode():
    raise SystemExit("Offline migrations are not supported")

with engine.connect() as connection:
    context.configure(connection=connection, target_metadata=Base.metadata)
    with context.begin_transaction():
        context.run_migrations()
