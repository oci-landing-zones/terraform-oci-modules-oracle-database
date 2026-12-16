# Copyright (c) 2025, Oracle and/or its affiliates. All rights reserved.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl.
locals {
  db_system_ids = {
    for key, entry in merge({}, var.db_system_dependency) : key => entry == null ? null : entry.id
  }
  kms_key_ids = {
    for key, entry in merge({}, var.kms_dependency) : key => try(entry.id, null)
  }

  # Default nullable maps without propagating password sensitivity to resource keys.
  legacy_admin_password_secret_id_inputs = merge({}, [
    for dbhome_key, dbhome in merge({}, var.cloud_db_homes_configuration) : {
      for database_key, database in merge({}, dbhome.database) :
      jsonencode([dbhome_key, database_key]) => try(trimspace(database.admin_password_secret_id), "")
    }
  ]...)

  legacy_backup_tde_password_secret_id_inputs = merge({}, [
    for dbhome_key, dbhome in merge({}, var.cloud_db_homes_configuration) : {
      for database_key, database in merge({}, dbhome.database) :
      jsonencode([dbhome_key, database_key]) => try(trimspace(database.backup_tde_password_secret_id), "")
    }
  ]...)

  legacy_encryption_hsm_password_secret_id_inputs = merge({}, flatten([
    for dbhome_key, dbhome in merge({}, var.cloud_db_homes_configuration) : [
      for database_key, database in merge({}, dbhome.database) : {
        for detail_key, detail in merge({}, database.encryption_key_location_details) :
        jsonencode([dbhome_key, database_key, detail_key]) => try(trimspace(detail.hsm_password_secret_id), "")
      }
    ]
  ])...)

  legacy_tde_wallet_password_secret_id_inputs = merge({}, [
    for dbhome_key, dbhome in merge({}, var.cloud_db_homes_configuration) : {
      for database_key, database in merge({}, dbhome.database) :
      jsonencode([dbhome_key, database_key]) => try(trimspace(database.tde_wallet_password_secret_id), "")
    }
  ]...)

  legacy_admin_password_secret_ids = {
    for key, secret_ref in local.legacy_admin_password_secret_id_inputs : key => secret_ref == "" ? null : (
      can(regex("^ocid1\\.vaultsecret\\.", secret_ref)) ? secret_ref : try(trimspace(var.secrets_dependency[secret_ref].id), null)
    )
  }

  legacy_backup_tde_password_secret_ids = {
    for key, secret_ref in local.legacy_backup_tde_password_secret_id_inputs : key => secret_ref == "" ? null : (
      can(regex("^ocid1\\.vaultsecret\\.", secret_ref)) ? secret_ref : try(trimspace(var.secrets_dependency[secret_ref].id), null)
    )
  }

  legacy_encryption_hsm_password_secret_ids = {
    for key, secret_ref in local.legacy_encryption_hsm_password_secret_id_inputs : key => secret_ref == "" ? null : (
      can(regex("^ocid1\\.vaultsecret\\.", secret_ref)) ? secret_ref : try(trimspace(var.secrets_dependency[secret_ref].id), null)
    )
  }

  legacy_tde_wallet_password_secret_ids = {
    for key, secret_ref in local.legacy_tde_wallet_password_secret_id_inputs : key => secret_ref == "" ? null : (
      can(regex("^ocid1\\.vaultsecret\\.", secret_ref)) ? secret_ref : try(trimspace(var.secrets_dependency[secret_ref].id), null)
    )
  }

  legacy_admin_passwords = merge({}, [
    for dbhome_key, dbhome in merge({}, var.cloud_db_homes_configuration) : {
      for database_key, database in merge({}, dbhome.database) :
      jsonencode([dbhome_key, database_key]) => sensitive(
        try(length(database.admin_password) > 0, false)
        ? database.admin_password
        : try(base64decode(data.oci_secrets_secretbundle.legacy_admin_password[jsonencode([dbhome_key, database_key])].secret_bundle_content[0].content), null)
      )
    }
  ]...)

  legacy_backup_tde_passwords = merge({}, [
    for dbhome_key, dbhome in merge({}, var.cloud_db_homes_configuration) : {
      for database_key, database in merge({}, dbhome.database) :
      jsonencode([dbhome_key, database_key]) => sensitive(
        try(length(database.backup_tde_password) > 0, false)
        ? database.backup_tde_password
        : try(base64decode(data.oci_secrets_secretbundle.legacy_backup_tde_password[jsonencode([dbhome_key, database_key])].secret_bundle_content[0].content), null)
      )
    }
  ]...)

  legacy_encryption_hsm_passwords = merge({}, flatten([
    for dbhome_key, dbhome in merge({}, var.cloud_db_homes_configuration) : [
      for database_key, database in merge({}, dbhome.database) : {
        for detail_key, detail in merge({}, database.encryption_key_location_details) :
        jsonencode([dbhome_key, database_key, detail_key]) => sensitive(
          try(length(detail.hsm_password) > 0, false)
          ? detail.hsm_password
          : try(base64decode(data.oci_secrets_secretbundle.legacy_encryption_hsm_password[jsonencode([dbhome_key, database_key, detail_key])].secret_bundle_content[0].content), null)
        )
      }
    ]
  ])...)

  legacy_tde_wallet_passwords = merge({}, [
    for dbhome_key, dbhome in merge({}, var.cloud_db_homes_configuration) : {
      for database_key, database in merge({}, dbhome.database) :
      jsonencode([dbhome_key, database_key]) => sensitive(
        try(length(database.tde_wallet_password) > 0, false)
        ? database.tde_wallet_password
        : try(base64decode(data.oci_secrets_secretbundle.legacy_tde_wallet_password[jsonencode([dbhome_key, database_key])].secret_bundle_content[0].content), null)
      )
    }
  ]...)

  # On Terraform 1.5.7, try() over a partially known dependency map can defer
  # an existing cluster's ID and force replacement of its DB Homes.
  vm_cluster_ids = {
    for key, cluster in merge({}, var.vm_cluster_dependency) : key => cluster == null ? null : cluster.id
  }

  cloud_db_homes = {
    for dbhome_key, dbhome in merge({}, var.cloud_db_homes_configuration) :
    dbhome_key => merge(dbhome, {
      vm_cluster_id_input = dbhome.vm_cluster_id
      kms_key_id_input    = dbhome.kms_key_id
      vm_cluster_id = dbhome.vm_cluster_id == null ? null : (
        can(regex("^ocid1\\.", dbhome.vm_cluster_id)) ? dbhome.vm_cluster_id : lookup(local.vm_cluster_ids, dbhome.vm_cluster_id, null)
      )
      db_system_id_input = dbhome.db_system_id
      db_system_id       = dbhome.db_system_id == null ? null : (can(regex("^ocid1\\.", dbhome.db_system_id)) ? dbhome.db_system_id : lookup(local.db_system_ids, dbhome.db_system_id, null))
      kms_key_id         = dbhome.kms_key_id == null ? null : can(regex("^ocid1\\.", dbhome.kms_key_id)) ? dbhome.kms_key_id : lookup(local.kms_key_ids, dbhome.kms_key_id, null)
      source             = dbhome.source
      # The OCI provider accepts source in any letter case.
      source_selector = upper(coalesce(dbhome.source, "VM_CLUSTER_NEW"))
      has_database_id = anytrue([for database in values(merge({}, dbhome.database)) : try(length(trimspace(database.database_id)) > 0, false)])
      has_backup_id   = anytrue([for database in values(merge({}, dbhome.database)) : try(length(trimspace(database.backup_id)) > 0, false)])
      defined_tags    = coalesce(try(dbhome.defined_tags, null), var.default_defined_tags)
      freeform_tags   = coalesce(try(dbhome.freeform_tags, null), var.default_freeform_tags)
    })
  }
}

data "oci_secrets_secretbundle" "legacy_admin_password" {
  for_each = { for key, secret_ref in local.legacy_admin_password_secret_id_inputs : key => local.legacy_admin_password_secret_ids[key] if secret_ref != "" }

  secret_id = each.value
  stage     = "CURRENT"

  lifecycle {
    precondition {
      condition     = each.value != null && can(regex("^ocid1\\.vaultsecret\\.", each.value))
      error_message = "admin_password_secret_id must be an OCI Vault secret OCID or a key in secrets_dependency."
    }
  }
}

data "oci_secrets_secretbundle" "legacy_backup_tde_password" {
  for_each = { for key, secret_ref in local.legacy_backup_tde_password_secret_id_inputs : key => local.legacy_backup_tde_password_secret_ids[key] if secret_ref != "" }

  secret_id = each.value
  stage     = "CURRENT"

  lifecycle {
    precondition {
      condition     = each.value != null && can(regex("^ocid1\\.vaultsecret\\.", each.value))
      error_message = "backup_tde_password_secret_id must be an OCI Vault secret OCID or a key in secrets_dependency."
    }
  }
}

data "oci_secrets_secretbundle" "legacy_encryption_hsm_password" {
  for_each = { for key, secret_ref in local.legacy_encryption_hsm_password_secret_id_inputs : key => local.legacy_encryption_hsm_password_secret_ids[key] if secret_ref != "" }

  secret_id = each.value
  stage     = "CURRENT"

  lifecycle {
    precondition {
      condition     = each.value != null && can(regex("^ocid1\\.vaultsecret\\.", each.value))
      error_message = "hsm_password_secret_id must be an OCI Vault secret OCID or a key in secrets_dependency."
    }
  }
}

data "oci_secrets_secretbundle" "legacy_tde_wallet_password" {
  for_each = { for key, secret_ref in local.legacy_tde_wallet_password_secret_id_inputs : key => local.legacy_tde_wallet_password_secret_ids[key] if secret_ref != "" }

  secret_id = each.value
  stage     = "CURRENT"

  lifecycle {
    precondition {
      condition     = each.value != null && can(regex("^ocid1\\.vaultsecret\\.", each.value))
      error_message = "tde_wallet_password_secret_id must be an OCI Vault secret OCID or a key in secrets_dependency."
    }
  }
}

locals {
  # Validity of Vault secret contents, kept as booleans outside condition
  # expressions: a failed condition prints every value it references, and the
  # OCI provider does not mark secret contents as sensitive.
  legacy_secret_content_valid = {
    for dbhome_key in keys(local.cloud_db_homes) : dbhome_key => merge([
      for attribute, bundles in {
        "admin_password_secret_id"                               = data.oci_secrets_secretbundle.legacy_admin_password
        "backup_tde_password_secret_id"                          = data.oci_secrets_secretbundle.legacy_backup_tde_password
        "encryption_key_location_details.hsm_password_secret_id" = data.oci_secrets_secretbundle.legacy_encryption_hsm_password
        "tde_wallet_password_secret_id"                          = data.oci_secrets_secretbundle.legacy_tde_wallet_password
        } : {
        for bundle_key, bundle in bundles :
        "database.${join(".", slice(jsondecode(bundle_key), 1, length(jsondecode(bundle_key))))}.${attribute}" => try(length(base64decode(bundle.secret_bundle_content[0].content)) > 0, false)
        if jsondecode(bundle_key)[0] == dbhome_key
      }
    ]...)
  }
}

resource "oci_database_db_home" "these" {
  for_each = local.cloud_db_homes

  # ----------------------------
  # Required / core attributes
  # ----------------------------
  display_name  = each.value.display_name
  db_version    = each.value.db_version
  source        = each.value.source
  vm_cluster_id = lookup(each.value, "vm_cluster_id", null)
  db_system_id  = each.value.db_system_id

  # ----------------------------
  # Optional metadata / config
  # ----------------------------
  database_software_image_id  = lookup(each.value, "database_software_image_id", null)
  enable_database_delete      = lookup(each.value, "enable_database_delete", null)
  is_desupported_version      = lookup(each.value, "is_desupported_version", null)
  is_unified_auditing_enabled = lookup(each.value, "is_unified_auditing_enabled", null)
  kms_key_id                  = each.value.kms_key_id
  kms_key_version_id          = lookup(each.value, "kms_key_version_id", null)
  defined_tags                = each.value.defined_tags
  freeform_tags               = merge(local.cislz_module_tag, each.value.freeform_tags)

  # Keep legacy inline CDBs in their original DB Home to preserve their state.
  # New standalone CDBs use databases_configuration and oci_database_database.
  dynamic "database" {
    for_each = each.value.database != null ? each.value.database : {}

    content {
      admin_password = local.legacy_admin_passwords[jsonencode([each.key, database.key])]
      db_name        = lookup(database.value, "db_name", null)
      db_workload    = lookup(database.value, "db_workload", null)

      pdb_name            = lookup(database.value, "pdb_name", null)
      character_set       = lookup(database.value, "character_set", null)
      ncharacter_set      = lookup(database.value, "ncharacter_set", null)
      pluggable_databases = lookup(database.value, "pluggable_databases", null)

      backup_id                  = lookup(database.value, "backup_id", null)
      backup_tde_password        = local.legacy_backup_tde_passwords[jsonencode([each.key, database.key])]
      database_id                = lookup(database.value, "database_id", null)
      database_software_image_id = lookup(database.value, "database_software_image_id", null)

      dynamic "db_backup_config" {
        for_each = lookup(database.value, "db_backup_config", null) != null ? database.value.db_backup_config : {}

        content {
          auto_backup_enabled       = lookup(db_backup_config.value, "auto_backup_enabled", null)
          auto_backup_window        = lookup(db_backup_config.value, "auto_backup_window", null)
          auto_full_backup_day      = lookup(db_backup_config.value, "auto_full_backup_day", null)
          auto_full_backup_window   = lookup(db_backup_config.value, "auto_full_backup_window", null)
          backup_deletion_policy    = lookup(db_backup_config.value, "backup_deletion_policy", null)
          recovery_window_in_days   = lookup(db_backup_config.value, "recovery_window_in_days", null)
          run_immediate_full_backup = lookup(db_backup_config.value, "run_immediate_full_backup", null)

          dynamic "backup_destination_details" {
            for_each = lookup(db_backup_config.value, "backup_destination_details", null) != null ? db_backup_config.value.backup_destination_details : {}

            content {
              dbrs_policy_id = lookup(backup_destination_details.value, "dbrs_policy_id", null)
              id             = lookup(backup_destination_details.value, "id", null)
              is_remote      = lookup(backup_destination_details.value, "is_remote", null)
              remote_region  = lookup(backup_destination_details.value, "remote_region", null)
              type           = lookup(backup_destination_details.value, "type", null)
            }
          }
        }
      }

      tde_wallet_password = local.legacy_tde_wallet_passwords[jsonencode([each.key, database.key])]
      key_store_id        = lookup(database.value, "key_store_id", null)
      kms_key_id          = lookup(database.value, "kms_key_id", null)
      kms_key_version_id  = lookup(database.value, "kms_key_version_id", null)
      vault_id            = lookup(database.value, "vault_id", null)
      defined_tags        = lookup(database.value, "defined_tags", null)
      freeform_tags       = merge(local.cislz_module_tag, coalesce(lookup(database.value, "freeform_tags", null), {}))

      dynamic "encryption_key_location_details" {
        for_each = lookup(database.value, "encryption_key_location_details", null) != null ? database.value.encryption_key_location_details : {}

        content {
          provider_type           = lookup(encryption_key_location_details.value, "provider_type", null)
          azure_encryption_key_id = lookup(encryption_key_location_details.value, "azure_encryption_key_id", null)
          hsm_password            = local.legacy_encryption_hsm_passwords[jsonencode([each.key, database.key, encryption_key_location_details.key])]
        }
      }

      time_stamp_for_point_in_time_recovery = lookup(database.value, "time_stamp_for_point_in_time_recovery", null)
    }
  }

  lifecycle {
    precondition {
      condition     = !(each.value.vm_cluster_id_input != null && each.value.db_system_id_input != null)
      error_message = "Only one of vm_cluster_id or db_system_id can be set for a DB Home."
    }

    precondition {
      condition     = !contains(["VM_CLUSTER_NEW", "VM_CLUSTER_DATABASE"], each.value.source_selector) ? true : (each.value.vm_cluster_id != null && can(regex("^ocid1\\.cloudvmcluster\\.", each.value.vm_cluster_id)))
      error_message = "vm_cluster_id must be a Cloud VM Cluster OCID or a key in vm_cluster_dependency."
    }

    precondition {
      condition     = contains(["NONE", "DATABASE"], each.value.source_selector) ? each.value.db_system_id != null : true
      error_message = "A DB Home with source NONE or DATABASE requires db_system_id. For a Cloud VM Cluster, use VM_CLUSTER_NEW or VM_CLUSTER_DATABASE with vm_cluster_id."
    }

    precondition {
      condition     = contains(["DATABASE", "VM_CLUSTER_DATABASE"], each.value.source_selector) ? each.value.has_database_id : true
      error_message = "A DB Home with source DATABASE or VM_CLUSTER_DATABASE requires the source database OCID in database.<key>.database_id."
    }

    # The OCI provider builds a DB System request for DB_BACKUP and a VM Cluster
    # request for VM_CLUSTER_BACKUP, so a backup restore needs the matching target.
    precondition {
      condition     = each.value.source_selector != "DB_BACKUP" ? true : each.value.db_system_id != null
      error_message = "source = \"DB_BACKUP\" restores a backup into a DB System and needs db_system_id. To restore a backup into a Cloud VM Cluster, use source = \"VM_CLUSTER_BACKUP\" with vm_cluster_id."
    }

    precondition {
      condition     = each.value.source_selector != "VM_CLUSTER_BACKUP" ? true : (each.value.vm_cluster_id != null && can(regex("^ocid1\\.cloudvmcluster\\.", each.value.vm_cluster_id)))
      error_message = "source = \"VM_CLUSTER_BACKUP\" restores a backup into a Cloud VM Cluster and needs vm_cluster_id: a Cloud VM Cluster OCID or a key in vm_cluster_dependency."
    }

    precondition {
      condition     = contains(["DB_BACKUP", "VM_CLUSTER_BACKUP"], each.value.source_selector) ? each.value.has_backup_id : true
      error_message = "A DB Home with source = \"DB_BACKUP\" or \"VM_CLUSTER_BACKUP\" restores a database backup and needs database.<key>.backup_id."
    }

    precondition {
      condition     = each.value.db_system_id_input == null ? true : (each.value.db_system_id != null && can(regex("^ocid1\\.dbsystem\\.", each.value.db_system_id)))
      error_message = "db_system_id must be a DB System OCID or a key in db_system_dependency."
    }

    precondition {
      condition     = each.value.kms_key_id_input == null ? true : (each.value.kms_key_id != null && can(regex("^ocid1\\.", each.value.kms_key_id)))
      error_message = "kms_key_id must be an OCID or a key in kms_dependency."
    }

    precondition {
      condition     = alltrue(values(local.legacy_secret_content_valid[each.key]))
      error_message = "The CURRENT version of each referenced Vault secret must contain nonempty Base64 content that decodes to UTF-8 text. Check: ${join(", ", [for attribute, valid in local.legacy_secret_content_valid[each.key] : attribute if !valid])}."
    }

    precondition {
      condition = alltrue([for database_key, database in coalesce(each.value.database, {}) : try(
        length(nonsensitive(local.legacy_admin_passwords[jsonencode([each.key, database_key])])) >= 9 &&
        length(nonsensitive(local.legacy_admin_passwords[jsonencode([each.key, database_key])])) <= 30 &&
        can(regex("^[A-Za-z0-9#_-]+$", nonsensitive(local.legacy_admin_passwords[jsonencode([each.key, database_key])]))) &&
        length(regexall("[A-Z]", nonsensitive(local.legacy_admin_passwords[jsonencode([each.key, database_key])]))) >= 2 &&
        length(regexall("[a-z]", nonsensitive(local.legacy_admin_passwords[jsonencode([each.key, database_key])]))) >= 2 &&
        length(regexall("[0-9]", nonsensitive(local.legacy_admin_passwords[jsonencode([each.key, database_key])]))) >= 2 &&
        length(regexall("[#_-]", nonsensitive(local.legacy_admin_passwords[jsonencode([each.key, database_key])]))) >= 2,
        false
      )])
      error_message = "The resolved legacy admin password needs to contain 2 uppercase, 2 lowercase, 2 numbers, 2 special characters (#, _, -), and length of 9 to 30 characters."
    }

    precondition {
      condition = alltrue([for database_key, database in coalesce(each.value.database, {}) : try(
        !try(length(database.tde_wallet_password) > 0, false) && local.legacy_tde_wallet_password_secret_id_inputs[jsonencode([each.key, database_key])] == "" ? true : (
          length(nonsensitive(local.legacy_tde_wallet_passwords[jsonencode([each.key, database_key])])) >= 9 &&
          length(nonsensitive(local.legacy_tde_wallet_passwords[jsonencode([each.key, database_key])])) <= 30 &&
          can(regex("^[A-Za-z0-9#_-]+$", nonsensitive(local.legacy_tde_wallet_passwords[jsonencode([each.key, database_key])]))) &&
          length(regexall("[A-Z]", nonsensitive(local.legacy_tde_wallet_passwords[jsonencode([each.key, database_key])]))) >= 2 &&
          length(regexall("[a-z]", nonsensitive(local.legacy_tde_wallet_passwords[jsonencode([each.key, database_key])]))) >= 2 &&
          length(regexall("[0-9]", nonsensitive(local.legacy_tde_wallet_passwords[jsonencode([each.key, database_key])]))) >= 2 &&
          length(regexall("[#_-]", nonsensitive(local.legacy_tde_wallet_passwords[jsonencode([each.key, database_key])]))) >= 2
        ),
        false
      )])
      error_message = "The resolved legacy TDE wallet password needs to contain 2 uppercase, 2 lowercase, 2 numbers, 2 special characters (#, _, -), and length of 9 to 30 characters."
    }

    ignore_changes = [
      db_version,
      database_software_image_id,
      database.0.admin_password,
      database.0.backup_tde_password,
      database.0.tde_wallet_password,
      defined_tags["Oracle-Tags.CreatedBy"],
      defined_tags["Oracle-Tags.CreatedOn"],
      database.0.defined_tags["Oracle-Tags.CreatedBy"],
      database.0.defined_tags["Oracle-Tags.CreatedOn"],
      # Creation-time operation. The provider reads "NONE" for imported DB Homes,
      # which would otherwise force replacement against the configured source.
      source
    ]
  }
}
