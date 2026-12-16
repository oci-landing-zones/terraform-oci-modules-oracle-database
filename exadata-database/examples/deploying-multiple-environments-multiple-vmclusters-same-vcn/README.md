# Create two Cloud VM Clusters in one VCN

The plan should create one Exadata infrastructure and two VM Clusters. Supply a separate client and backup subnet pair for each cluster in the same VCN. This example leaves both clusters without DB Homes.

Select the availability domain for the infrastructure and provide your maintenance contact email. For each VM Cluster, supply the client and backup subnets from its VCN. Match any NSGs to that VCN. Check the shape, capacity, hostnames and Grid Infrastructure version in your target region.

The template enables a [freeze period for cloud automation updates](https://docs.oracle.com/en-us/iaas/tools/terraform-provider-oci/latest/docs/r/database_cloud_vm_cluster.html). Choose a future start and end date within a 45-day window. To allow updates throughout the year, remove the `freeze_period` block and set `is_freeze_period_enabled = false`.

See the [input template](./input.auto.tfvars.template) and the [module configuration reference](../../SPEC.md).

## Using this example

1. Copy `input.auto.tfvars.template` to `input.auto.tfvars` in this directory.
2. Set the tenancy OCID, region, and authentication values in your copy. Uncomment the corresponding assignments if needed. Replace the resource placeholders with values for your deployment. See [OCI provider authentication](https://docs.oracle.com/en-us/iaas/Content/dev/terraform/tutorials/tf-provider.htm#prepare).
3. From this directory, generate a plan and compare it with the resources described above.

   ```shell
   terraform init
   terraform plan -out=plan.out
   ```

4. If the proposed actions and target resources are correct, apply the reviewed plan with `terraform apply plan.out`. Restrict access to saved plans and state files, which can contain credentials.
