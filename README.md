# RHACS Scanning of Private Quay Images with Clair Disabled

This walkthrough shows how to scan a private Red Hat Quay image with Red Hat Advanced Cluster Security (RHACS) while Clair is disabled. The image stays in Quay without being deployed. The scan results are shown in the RHACS dashboard.

## Prerequisites

- An OpenShift cluster with the Red Hat Quay Operator and RHACS Central installed. The demo used ROSA with Hosted Control Planes and RHACS 5.0.1.
- Access to configure the `QuayRegistry` resource and its configuration Secret.
- A private Amazon S3 bucket if using external object storage, as in this demo.
- Podman and a directory containing a `Containerfile` or `Dockerfile` for the sample image.

## 1. Create the Quay registry and configure object storage

1. In the OpenShift web console, go to **Operators → Installed Operators → Red Hat Quay → Quay Registry**.
2. Select **Create QuayRegistry**. Choose a name and namespace for the registry.
3. If the rollout reports `ObjectStorageComponentDependencyError` and the `objectbucket.io/v1alpha1` API is unavailable, configure external object storage. The demo used an existing private S3 bucket in `us-east-2` once the bucket had been provisioned.
4. Locate the Secret referenced by `spec.configBundleSecret` in the `QuayRegistry` YAML. If the field is empty, create a configuration Secret with a `config.yaml` key in the same namespace and reference it in `spec.configBundleSecret`.
5. Merge the following settings into `config.yaml`. Replace the bucket, region, endpoint, and credential placeholders with values for your environment. Store credentials in the OpenShift Secret and use placeholders in the wiki.

   ```yaml
   DISTRIBUTED_STORAGE_CONFIG:
     default:
       - S3Storage
       - host: s3.us-east-2.amazonaws.com
         s3_region: us-east-2
         s3_bucket: "<bucket-name>"
         s3_access_key: "<access-key-id>"
         s3_secret_key: "<secret-access-key>"
         storage_path: /datastorage/registry
   DISTRIBUTED_STORAGE_DEFAULT_LOCATIONS: []
   DISTRIBUTED_STORAGE_PREFERENCE:
     - default
   ```

6. In the `QuayRegistry` YAML, set `objectstorage` to `managed: false` under `spec.components`. This tells the Operator that external storage is configured in the bundle.

[Red Hat Quay Operator configuration](https://docs.redhat.com/en/documentation/red_hat_quay/3.18/html/configure_red_hat_quay/operator-components-intro)

## 2. Disable Clair and its database

1. In the same `config.yaml`, set:

   ```yaml
   FEATURE_SECURITY_SCANNER: false
   ```

2. In the `QuayRegistry` YAML, update the existing `clair` and `clairpostgres` entries under `spec.components`. With external object storage, the three relevant entries are:

   ```yaml
   - kind: objectstorage
     managed: false
   - kind: clair
     managed: false
   - kind: clairpostgres
     managed: false
   ```

   Merge these entries into the existing list. The `postgres` component is Quay's application database. The `clairpostgres` component is the database for Clair.

3. Save the configuration and let the Operator reconcile. In the OpenShift console, verify that the Quay application deployment is ready and that the registry route opens. Confirm that the effective Quay configuration has `FEATURE_SECURITY_SCANNER: false`.

[Red Hat Quay security scanner configuration](https://docs.redhat.com/en/documentation/red_hat_quay/3.18/html/configure_red_hat_quay/config-fields-optional-intro)

## 3. Create a private repository and push a sample image


1. Open the Quay route and sign in. If this is a new lab registry, create the initial user using the configured authentication method.
2. Create a **private** repository named `scan-demo`. This example uses `quayadmin` as the repository namespace. A personal namespace works for the demo.
3. Build and push the image. Use the Quay hostname without `https://` and keep the repository path lowercase.

   ```bash
   QUAY_HOST='<quay-route-hostname>'
   QUAY_NAMESPACE='quayadmin'
   DEMO_DIR='<path-to-image-build-directory>'
   QUAY_IMAGE="$QUAY_HOST/$QUAY_NAMESPACE/scan-demo:v1"

   podman login --username "$QUAY_NAMESPACE" "$QUAY_HOST"
   podman build --platform linux/amd64 --tag "$QUAY_IMAGE" "$DEMO_DIR"
   podman push "$QUAY_IMAGE"
   ```

4. In Quay, open the repository and confirm that it is **Private** and that the **v1** tag is present.

## 4. Grant RHACS read access to the private repository

1. In Quay, open **Robot Accounts** for the repository namespace and create a robot named `rhacs_scanner`.
2. In the `scan-demo` repository settings, grant the robot **Read** permission.
3. Copy the exact username Quay displays, such as `quayadmin+rhacs_scanner`. Use the robot token as the password.
4. Verify that the robot can pull the private image. Enter the token at the password prompt.

   ```bash
   podman login --username "${QUAY_NAMESPACE}+rhacs_scanner" "$QUAY_HOST"
   podman pull --platform linux/amd64 "$QUAY_IMAGE"
   ```

## 5. Connect RHACS to Quay

1. In RHACS Central, go to **Platform Configuration → Integrations → Red Hat Quay.io** and select **New integration**.
2. Configure the integration as follows:

   | Field | Value |
   | --- | --- |
   | Integration name | `quay-private-registry` |
   | Type | **Registry** |
   | Endpoint | `https://<quay-route-hostname>` |
   | Username | The exact Quay robot username, such as `quayadmin+rhacs_scanner` |
   | Password | The Quay robot token |
   | OAuth token | Leave blank for this robot-account configuration |

3. Keep TLS certificate validation enabled. Select **Test**, then save the integration. If editing credentials on an existing integration, select **Update stored credentials** and enter the robot token again.

[Red Hat documentation for Quay registry integrations](https://docs.redhat.com/en/documentation/red_hat_advanced_cluster_security_for_kubernetes/5.0/html/integrating/integrate-with-image-registries)

## 6. Watch the image and verify the scan in RHACS

1. In RHACS Central, go to **Vulnerability Management → Results → More Views → Inactive images**.
2. Select **Manage watched images** and enter the full image reference without `https://`:

   ```text
   <quay-route-hostname>/quayadmin/scan-demo:v1
   ```

3. Select **Add image to watch list**, then confirm that the image appears in the watch list.
4. Close the dialog and stay in **Inactive images**. Search for `scan-demo` and open the matching image.
5. Verify the **scan time** and review the **CVE results**. If the image is absent from this view, check **More Views → Images without CVEs**. Open the image details and check for scan errors before reporting zero CVEs.

[Red Hat documentation for inactive images and vulnerability results](https://docs.redhat.com/en/documentation/red_hat_advanced_cluster_security_for_kubernetes/4.11/html/operating/managing-vulnerabilities)

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Quay rollout is blocked because `objectbucket.io/v1alpha1` is unavailable | For external S3, verify that `objectstorage` is set to `managed: false` and the config bundle contains the S3 settings. |
| Podman reports that the repository name must be lowercase | Replace any uppercase placeholder in the image reference with the actual lowercase Quay namespace. |
| RHACS reports `no matching image registries found` | Verify that a saved **Registry** integration uses the exact hostname in the image reference. |
| Quay returns `401` when RHACS requests the private image manifest | Verify repository **Read** access and re-enter the exact robot username and token. In the demo, the username was `quayadmin+rhacs_scanner`. A hyphen in place of the underscore caused the failure. |
| The integration test passes, but adding the image fails | Confirm the robot can pull the exact private image with Podman. Adding the image through RHACS verifies access to that specific repository and tag. |
| The image is on the watch list but is missing from **User Workloads** | Open **More Views → Inactive images** to see results for the undeployed image. This was the view that showed the demo image. |

## Demo evidence

1. **Quay configuration** showing Clair disabled.
2. **Quay repository** showing the private `scan-demo` repository and its `v1` tag.
3. **RHACS Inactive images** showing the image details, scan time, and vulnerability results.

The demo verified that RHACS could scan a private image stored in Quay while Clair was disabled and display the result in the RHACS dashboard without deploying the image.

## Next step

[Gate Quay Image Promotion with RHACS and GitHub Actions](./rhacs-quay-image-promotion-gate.md)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/1.png?raw=true)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/2.png?raw=true)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/3.png?raw=true)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/4.png?raw=true)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/5.png?raw=true)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/6.png?raw=true)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/7.png?raw=true)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/8.png?raw=true)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/9.png?raw=true)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/10.png?raw=true)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/11.png?raw=true)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/12.png?raw=true)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/13.png?raw=true)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/14.png?raw=true)

![RHACS scan results for the private Quay image](https://github.com/DexHat/rhacs-scanning/blob/rhacs-scanning/docs/15.png?raw=true)
