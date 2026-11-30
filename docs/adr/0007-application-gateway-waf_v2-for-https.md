# 0007. Application Gateway WAF_v2 for HTTPS

**Status:** accepted, 2026-11-28 (decisions 0001 to 0006 date from the build on 27/11/2026).

## Context

HTTPS needs something to terminate TLS. Azure Front Door is refused on free-trial subscriptions (implementation log 4.19), and a third-party certificate authority was ruled out.

## Decision

Application Gateway WAF_v2 in its own subnet. TLS ends there with a certificate that Key Vault issues itself, the WAF runs OWASP 3.2 in Prevention mode, and the backend is an internal load balancer with a fixed private IP.

## Consequences

Encryption in transit and a WAF, entirely from Azure services. The certificate is self-issued, so browsers warn: no Azure service issues a trusted certificate for a `cloudapp.azure.com` name. A trusted one needs a domain of one's own and a certificate authority. v1 was not considered: it is retired.
