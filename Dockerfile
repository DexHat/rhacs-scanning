# Passing candidate
FROM registry.access.redhat.com/ubi9/ubi-minimal:latest

USER 0

RUN microdnf update -y \
    && rpm -q ca-certificates glibc glibc-common \
    && microdnf clean all

LABEL purpose="rhacs-policy-gate-pass-demo"
USER 1001

# Blocked test
# FROM ally-registry-quay-stackrox.apps.rosa.ally-cluster1.o2jz.p3.openshiftapps.com/quayadmin/scan-demo:v1
# LABEL purpose="rhacs-policy-gate-fail-demo"
