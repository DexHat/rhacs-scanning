# Passing candidate
#FROM docker.io/library/busybox:musl
#LABEL purpose="rhacs-policy-gate-pass-demo"
#USER 1001
#CMD ["sh", "-c", "echo RHACS promotion demo"]

# Blocked test
 FROM ally-registry-quay-stackrox.apps.rosa.ally-cluster1.o2jz.p3.openshiftapps.com/quayadmin/scan-demo:v1
 LABEL purpose="rhacs-policy-gate-fail-demo"
