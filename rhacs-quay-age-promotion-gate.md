# Gate Quay Image Promotion with RHACS and GitHub Actions

This walkthrough shows how GitHub Actions uses Red Hat Advanced Cluster Security (RHACS) to check an image before promoting it to a private Red Hat Quay release repository. Clair stays disabled throughout the demo.

The workflow builds the image, pushes it to a private staging repository, and checks that exact image by digest. If the RHACS build policy check passes, GitHub Actions copies the image to the release repository. If the check fails, the workflow stops before promotion. The staged image remains available for investigation.

## What the GitHub Actions workflow does

The `.github/workflows/rhacs-quay-policy-gate.yml` workflow builds a candidate
image from the branch's `Dockerfile` and pushes it to the private Quay staging
repository. It resolves the candidate's digest and runs `roxctl image check`
against that exact image.

The Quay registry integration gives RHACS read access to the private staged
image. GitHub Actions triggers the policy check directly, so the candidate can
be evaluated without adding it to the RHACS watch list.

If the policy check passes, the workflow copies the checked image to the private
release repository. If the check fails, GitHub Actions skips promotion and the
candidate remains in staging.

## Prerequisite

Complete [Scan Private Quay Images with RHACS and Clair Disabled](./README.md). Confirm that RHACS can scan a private image in `quayadmin/scan-demo` and display its results under **Vulnerability Management → Results → More Views → Inactive images**.

## 1. Create the release repository and grant CI access

1. In Quay, create a private repository named `quayadmin/scan-demo-release`.
2. Under **Robot Accounts**, create a robot named `rhacs_ci`. Copy the exact username Quay displays, such as `quayadmin+rhacs_ci`, and save its token for GitHub Actions.
3. Grant the robot **Write** access to both repositories.

| Repository | Purpose | CI robot access |
| --- | --- | --- |
| `quayadmin/scan-demo` | Stores candidate images for RHACS scanning and policy evaluation | Write |
| `quayadmin/scan-demo-release` | Receives images that pass the policy check | Write |

Keep the `rhacs_scanner` robot from the first walkthrough on the RHACS registry integration. It needs **Read** access to the staging repository. The workflow uses the `rhacs_ci` robot to push and promote images.

## 2. Create the RHACS build policy

In RHACS Central, open **Platform Configuration → Policy Management → Create policy**.

| Setting | Value |
| --- | --- |
| Name | `Block images with critical CVEs` |
| Policy severity | **Critical** |
| Category | **Vulnerability Management** |
| Lifecycle stage | **Build** |
| Action | **Inform and enforce** |

In **Rules**, add the following criteria to the same rule so that all three must match.

| Criterion | Value |
| --- | --- |
| Image registry | The exact Quay hostname, without `https://` |
| Image name | `quayadmin/scan-demo` |
| Severity | **Is equal to → Critical** |

The policy severity in **Details** labels the policy. The **Severity** criterion in **Rules** evaluates the vulnerability rating.

For this demo, the rule criteria scope the policy to the staging repository. Review the policy, save it, and verify that it is enabled.

### What this policy enforces

The `Block images with critical CVEs` policy is an enforced build policy scoped
to the configured Quay staging repository. It flags a candidate image when
RHACS identifies a vulnerability rated Critical. When the policy is violated,
`roxctl image check` returns a failure and GitHub Actions skips promotion.

Other enforced build policies can also fail the check. A passing result means
the candidate passed the enforced policies evaluated in that run.

## 3. Configure GitHub Actions credentials

1. In RHACS Central, go to **Platform Configuration → Integrations → API Token** and generate a token with the **Continuous Integration** role.
2. In the GitHub repository, open **Settings → Secrets and variables → Actions**.
3. Add the following **repository secrets** and **repository variables**.

| Type | Name | Value |
| --- | --- | --- |
| Secret | `ROX_API_TOKEN` | RHACS API token for the Continuous Integration role |
| Secret | `QUAY_USERNAME` | Exact Quay CI robot username, such as `quayadmin+rhacs_ci` |
| Secret | `QUAY_PASSWORD` | Quay CI robot token |
| Variable | `ROX_ENDPOINT` | RHACS Central route hostname with `:443`, without `https://` |
| Variable | `QUAY_REGISTRY` | Quay route hostname, without `https://` or a trailing slash |

The GitHub Actions runner must be able to reach both the Quay and RHACS Central routes. RHACS must also be able to reach the Quay registry to scan the staged image.

## 4. Add the GitHub Actions workflow

Save the following as `.github/workflows/rhacs-quay-policy-gate.yml`.

The download uses `roxctl` 5.0.1 to match the demo's RHACS version. This workflow includes `--insecure-skip-tls-verify` for the lab Central certificate. For a shared or production environment, configure the runner to trust Central's certificate and remove that flag.

```yaml
name: RHACS Quay image promotion gate

on:
  workflow_dispatch:

permissions:
  contents: read

jobs:
  check-and-promote:
    runs-on: ubuntu-latest

    env:
      QUAY_REGISTRY: ${{ vars.QUAY_REGISTRY }}
      ROX_ENDPOINT: ${{ vars.ROX_ENDPOINT }}
      ROXCTL_VERSION: "5.0.1"

    steps:
      - name: Check out repository
        uses: actions/checkout@v4

      - name: Install Skopeo
        run: |
          sudo apt-get update
          sudo apt-get install -y skopeo

      - name: Log in to Quay
        env:
          QUAY_USERNAME: ${{ secrets.QUAY_USERNAME }}
          QUAY_PASSWORD: ${{ secrets.QUAY_PASSWORD }}
        run: |
          printf '%s' "$QUAY_PASSWORD" |
            docker login "$QUAY_REGISTRY" \
              --username "$QUAY_USERNAME" --password-stdin

      - name: Build and push candidate to staging
        run: |
          staging_repo="$QUAY_REGISTRY/quayadmin/scan-demo"
          release_repo="$QUAY_REGISTRY/quayadmin/scan-demo-release"
          tag="demo-${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}"

          docker build --tag "$staging_repo:$tag" .
          docker push "$staging_repo:$tag"

          digest="$(skopeo inspect \
            --authfile "$HOME/.docker/config.json" \
            --format '{{.Digest}}' "docker://$staging_repo:$tag")"

          printf 'STAGING_IMAGE=%s@%s\n' "$staging_repo" "$digest" >> "$GITHUB_ENV"
          printf 'RELEASE_IMAGE=%s:%s\n' "$release_repo" "$tag" >> "$GITHUB_ENV"
          printf 'Candidate digest: %s\nRelease tag: %s\n' "$digest" "$tag"

      - name: Download roxctl
        run: |
          curl --fail --silent --show-error --location \
            "https://mirror.openshift.com/pub/rhacs/assets/${ROXCTL_VERSION}/bin/Linux/roxctl" \
            --output "$RUNNER_TEMP/roxctl"
          chmod +x "$RUNNER_TEMP/roxctl"

      - name: Check RHACS build policies
        env:
          ROX_API_TOKEN: ${{ secrets.ROX_API_TOKEN }}
        run: |
          "$RUNNER_TEMP/roxctl" -e "$ROX_ENDPOINT" \
            --insecure-skip-tls-verify \
            image check --image "$STAGING_IMAGE" --force

      - name: Promote image to release
        if: ${{ success() }}
        run: |
          skopeo copy --preserve-digests \
            --authfile "$HOME/.docker/config.json" \
            "docker://$STAGING_IMAGE" "docker://$RELEASE_IMAGE"
          printf 'Promoted %s to %s\n' "$STAGING_IMAGE" "$RELEASE_IMAGE"
```

Commit the workflow to the default branch so you can start it manually from the **Actions** tab. Each test branch needs a `Dockerfile` at the repository root.

## 5. Test the blocked path

1. Create a test branch such as `demo-block`.
2. Add the following `Dockerfile`. Replace `<quay-route-hostname>` with your Quay hostname. Use a private lab image that RHACS already shows as having a Critical CVE.

   ```dockerfile
   FROM <quay-route-hostname>/quayadmin/scan-demo:v1
   LABEL demo.scenario="blocked"
   ```

This Dockerfile uses `quayadmin/scan-demo:v1`, the vulnerable image prepared
for the private Quay scanning demo, as its base. GitHub Actions builds and pushes
a new candidate from that base. RHACS evaluates the new candidate by its digest.

3. Go to **Actions → RHACS Quay image promotion gate → Run workflow**, select `demo-block`, and run it.
4. Open **Check RHACS build policies** and verify that it lists `Block images with critical CVEs` as a failing policy.
5. Confirm that **Promote image to release** was skipped. In Quay, check that the run's `demo-...` tag exists in `scan-demo` and is absent from `scan-demo-release`.

In the lab run, `roxctl` exited with code `1`. The output listed two enforced policy violations, including `Block images with critical CVEs` and the existing `Fixable Severity at least Important` policy. Other enabled build policies can also block promotion.

## 6. Test the successful path

1. Create a second test branch such as `demo-pass`.
2. Add a `Dockerfile` using a base image that meets the enabled RHACS build policies. The following is a candidate for the lab. Its results depend on the version pulled, the available vulnerability data, and your enabled policies.

   ```dockerfile
   FROM registry.access.redhat.com/ubi9/ubi-micro:latest
   LABEL demo.scenario="promoted"
   ```
This Dockerfile uses UBI Micro as a candidate for the passing test. Confirm
that the RHACS policy check and the promotion step both succeed. Then verify in
Quay that the release tag points to the same digest RHACS evaluated.

3. Run the same workflow against `demo-pass`.
4. Verify that **Check RHACS build policies** and **Promote image to release** both succeed.
5. In Quay, open `quayadmin/scan-demo-release` and confirm that the new `demo-...` tag points to the same digest checked by RHACS.

A successful run shows that the image passed the enforced build policies. To show zero detected CVEs, separately verify a completed RHACS scan for the same digest under **Vulnerability Management → Results → More Views → Images without CVEs**.

## What to show in the demo

| Scenario | GitHub Actions evidence | Quay evidence |
| --- | --- | --- |
| Image violates an enforced build policy | RHACS check fails and promotion is skipped | The run's tag appears in staging only |
| Image passes the enforced build policies | RHACS check and promotion both succeed | The release tag points to the checked digest |

Restrict write access to the release repository to approved automation and administrators so routine publishing goes through the pipeline.

## References

- [Red Hat RHACS 5.0 roxctl CLI documentation](https://docs.redhat.com/en/documentation/red_hat_advanced_cluster_security_for_kubernetes/5.0/html/roxctl_cli/)
- [Scan Private Quay Images with RHACS and Clair Disabled](./README.md)
