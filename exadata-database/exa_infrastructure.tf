# Copyright (c) 2025, Oracle and/or its affiliates. All rights reserved.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl.

locals {
  compartment_ids = {
    for key, entry in merge({}, var.compartments_dependency) : key => try(entry.id, null)
  }
  default_compartment_id = var.default_compartment_id != null ? (
    can(regex("^ocid1\\.(compartment|tenancy)\\.", var.default_compartment_id)) ? var.default_compartment_id : lookup(local.compartment_ids, var.default_compartment_id, null)
  ) : null
  subscription_ids = {
    for key, entry in merge({}, var.subscription_dependency) : key => try(entry.id, null)
  }

  cloud_exadata_infrastructures = {
    for infra_key, infra in coalesce(try(var.cloud_exadata_infrastructures_configuration.cloud_exadata_infrastructures, null), {}) :
    infra_key => merge(infra, {
      compartment_id_input = infra.compartment_id != null ? infra.compartment_id : var.default_compartment_id
      compartment_id = infra.compartment_id != null ? (
        can(regex("^ocid1\\.(compartment|tenancy)\\.", infra.compartment_id)) ? infra.compartment_id : lookup(local.compartment_ids, infra.compartment_id, null)
      ) : local.default_compartment_id
      subscription_id_input = infra.subscription_id
      subscription_id = infra.subscription_id == null ? null : (
        can(regex("^ocid1\\.", infra.subscription_id)) ? infra.subscription_id : lookup(local.subscription_ids, infra.subscription_id, null)
      )
    })
  }
}

data "oci_identity_availability_domains" "ads" {
  for_each       = local.cloud_exadata_infrastructures
  compartment_id = each.value.compartment_id

  lifecycle {
    precondition {
      condition     = each.value.compartment_id != null && can(regex("^ocid1\\.(compartment|tenancy)\\.", each.value.compartment_id))
      error_message = "compartment_id must be a compartment OCID, the tenancy OCID for the root compartment, or a key in compartments_dependency."
    }
  }
}


resource "oci_database_cloud_exadata_infrastructure" "these" {
  for_each = local.cloud_exadata_infrastructures

  display_name   = each.value.display_name
  shape          = each.value.shape
  compartment_id = each.value.compartment_id
  # With no explicit domain, creation uses the first name in sorted order.
  availability_domain = each.value.availability_domain != null ? each.value.availability_domain : (
    try(sort([for ad in data.oci_identity_availability_domains.ads[each.key].availability_domains : ad.name])[0], null)
  )
  compute_count = each.value.compute_count
  dynamic "customer_contacts" {
    for_each = each.value.customer_contacts != null ? [each.value.customer_contacts] : []
    content {
      email = customer_contacts.value.email
    }
  }

  database_server_type = each.value.database_server_type
  defined_tags         = each.value.defined_tags != null ? each.value.defined_tags : var.default_defined_tags
  freeform_tags        = merge(local.cislz_module_tag, each.value.freeform_tags != null ? each.value.freeform_tags : var.default_freeform_tags)

  dynamic "maintenance_window" {
    for_each = each.value.maintenance_window != null ? [each.value.maintenance_window] : var.cloud_exadata_infrastructures_configuration.default_maintenance_window != null ? [var.cloud_exadata_infrastructures_configuration.default_maintenance_window] : []
    content {
      custom_action_timeout_in_mins = try(maintenance_window.value.custom_action_timeout_in_mins, null)
      dynamic "days_of_week" {
        for_each = maintenance_window.value.days_of_week != null ? maintenance_window.value.days_of_week : []
        content {
          name = days_of_week.value
        }
      }
      hours_of_day                     = maintenance_window.value.hours_of_day != null ? (length(maintenance_window.value.hours_of_day) > 0 ? maintenance_window.value.hours_of_day : null) : null
      is_custom_action_timeout_enabled = try(maintenance_window.value.is_custom_action_timeout_enabled, null)
      is_monthly_patching_enabled      = try(maintenance_window.value.is_monthly_patching_enabled, null)
      lead_time_in_weeks               = maintenance_window.value.lead_time_in_weeks != null ? maintenance_window.value.lead_time_in_weeks : null

      dynamic "months" {
        for_each = maintenance_window.value.months != null ? maintenance_window.value.months : []
        content {
          name = months.value
        }
      }
      patching_mode  = try(maintenance_window.value.patching_mode, null)
      preference     = try(maintenance_window.value.preference, null)
      weeks_of_month = maintenance_window.value.weeks_of_month != null ? (length(maintenance_window.value.weeks_of_month) > 0 ? maintenance_window.value.weeks_of_month : null) : null
    }
  }

  storage_count       = each.value.storage_count
  storage_server_type = each.value.storage_server_type
  subscription_id     = each.value.subscription_id

  lifecycle {
    precondition {
      condition     = each.value.compartment_id != null && can(regex("^ocid1\\.(compartment|tenancy)\\.", each.value.compartment_id))
      error_message = "compartment_id must be a compartment OCID, the tenancy OCID for the root compartment, or a key in compartments_dependency."
    }

    precondition {
      condition     = each.value.subscription_id_input == null ? true : (each.value.subscription_id != null && can(regex("^ocid1\\.", each.value.subscription_id)))
      error_message = "subscription_id must be an OCID or a key in subscription_dependency."
    }

    ignore_changes = [
      # The Availability Domain of existing infrastructure cannot change. When it
      # defaults to the discovered AD, a lookup deferred to apply (for example by
      # a module-level depends_on with pending changes) must not force replacement.
      availability_domain,
      defined_tags["Oracle-Tags.CreatedBy"],
      defined_tags["Oracle-Tags.CreatedOn"]
    ]
  }
}
