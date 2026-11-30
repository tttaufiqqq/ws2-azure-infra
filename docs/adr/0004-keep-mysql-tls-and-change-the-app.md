# 0004. Keep MySQL's TLS requirement and change the app

**Status:** accepted, 2026-11-28 (decisions 0001 to 0006 date from the build on 27/11/2026).

## Context

Azure MySQL requires TLS and the app connected without it.

## Decision

The server keeps TLS required. The app passes a CA path per MySQL connection (`DB1_SSL_CA` to `DB3_SSL_CA`).

## Consequences

The server stays secure at the cost of a small app change. MariaDB on the VM has no TLS and gets no CA path; it is reachable only from the AKS subnet by an NSG rule.
