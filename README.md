# Private Quay Image Scanning and Promotion with RHACS

Two standalone walkthroughs for using Red Hat Advanced Cluster Security
(RHACS) with private Red Hat Quay repositories while Clair is disabled.

## Walkthroughs

### [Scan private Quay images with RHACS](./rhacs-private-quay-scanning.md)

Configure Quay with Amazon S3 storage, disable Clair, and give RHACS read
access to a private repository using a Quay robot account. Add a sample
image to the RHACS watch list and review its vulnerability results without
deploying it. The walkthrough includes screenshots and troubleshooting.

### [Gate Quay image promotion with RHACS and GitHub Actions](./rhacs-quay-age-promotion-gate.md)

Configure an RHACS build policy and a GitHub Actions workflow that checks
a staged image by digest before promoting it to a private release repository.
The walkthrough documents the blocked run and shows how to verify a successful
promotion.

The [Dockerfile](./Dockerfile) defines the sample image for the promotion demo.
