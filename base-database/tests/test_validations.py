# Copyright (c) 2026 Oracle and/or its affiliates.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl.

"""Run with TERRAFORM_BIN=/path/to/terraform python3 base-database/tests/test_validations.py."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


class DatabaseInputs(unittest.TestCase):
    def plan(self, configuration, expected_error=None, expected_policy_keys=None,
             expected_compute=None):
        terraform = os.environ.get("TERRAFORM_BIN", "terraform")
        module = Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            shutil.copy(module / "variables.tf", work)
            shutil.copy(module / "locals.tf", work)
            # Replace only the locals that read OCI data sources. Exercise the
            # actual policy selection expression even when the policy is absent.
            (work / "override.tf").write_text("""
locals {
  db_system_container_passwords  = {}
  additional_pdb_admin_passwords = {}
  db_system_dbrs_policy_ids      = {}
}
""")
            (work / "outputs.tf").write_text(
                'output "policy_keys" { value = local.oracle_recovery_policy_keys }\n'
                'output "compute" { value = local.db_system_compute }\n'
            )
            inputs = {"tenancy_ocid": "test", "db_systems_configuration": configuration}
            (work / "test.tfvars.json").write_text(json.dumps(inputs))
            result = subprocess.run(
                [terraform, "plan", "-input=false", "-no-color",
                 "-var-file=test.tfvars.json", "-out=test.plan"],
                cwd=work, text=True, capture_output=True,
            )
            if result.returncode == 0 and (expected_policy_keys is not None or expected_compute is not None):
                plan = json.loads(subprocess.check_output(
                    [terraform, "show", "-json", "test.plan"], cwd=work,
                ))
                outputs = plan["planned_values"]["outputs"]
                if expected_policy_keys is not None:
                    self.assertEqual(outputs["policy_keys"]["value"], expected_policy_keys)
                if expected_compute is not None:
                    self.assertEqual(outputs["compute"]["value"], expected_compute)
        if expected_error is None:
            self.assertEqual(result.returncode, 0, result.stderr)
        else:
            self.assertEqual(result.returncode, 1, result.stderr)
            self.assertIn(expected_error, " ".join(result.stderr.split()))
            self.assertNotIn("Invalid function argument", result.stderr)
            self.assertNotIn("Attempt to get attribute from null value", result.stderr)

    @staticmethod
    def system(**database):
        return {"db_systems": {"example": {
            "display_name": "example",
            "compartment_id": "db",
            "subnet_id": "client",
            "ssh_public_keys": ["test"],
            "db_home": {"database": {"db_name": "EXAMPLE", "db_version": "19.32.0.0", **database}},
        }}}

    def test_optional_configuration(self):
        self.plan(None)
        self.plan({}, "must contain at least one DB System")

    def test_ocpu_and_ecpu_systems(self):
        system = self.system(admin_password_secret_id="admin")["db_systems"]["example"]
        systems = {
            "default": system,
            "legacy": dict(system, cpu_core_count=2),
            "explicit_null": dict(system, cpu_core_count=None),
            "ecpu": dict(system, shape="VM.BaseDB.x86", compute_model="ECPU", compute_count=4,
                         db_system_options={"storage_management": "LVM"}),
        }
        self.plan({"db_systems": systems}, expected_compute={
            "default": {"cpu_core_count": 1, "compute_model": None, "compute_count": None},
            "legacy": {"cpu_core_count": 2, "compute_model": None, "compute_count": None},
            "explicit_null": {"cpu_core_count": 1, "compute_model": None, "compute_count": None},
            "ecpu": {"cpu_core_count": None, "compute_model": "ECPU", "compute_count": 4},
        })

    def test_invalid_compute_settings(self):
        for settings in [
            {"cpu_core_count": 0},
            {"compute_count": 4},
            {"compute_model": "ECPU"},
            {"compute_model": "INVALID", "compute_count": 4},
            {"compute_model": "ECPU", "compute_count": 4, "cpu_core_count": 1},
            {"compute_model": "ECPU", "compute_count": 0},
            {"compute_model": "ECPU", "compute_count": -4},
            {"compute_model": "ECPU", "compute_count": 1.5},
        ]:
            with self.subTest(settings=settings):
                configuration = self.system(admin_password_secret_id="admin")
                configuration["db_systems"]["example"].update(settings)
                self.plan(configuration, "Use a positive cpu_core_count")

    def test_password_sources(self):
        self.plan(self.system(admin_password="AaBb123##"))
        self.plan(self.system(admin_password_secret_id="admin"))
        self.plan(self.system(admin_password="", admin_password_secret_id="admin"))
        self.plan(self.system(admin_password=""), "must define exactly one")
        self.plan(self.system(admin_password="weak"), "Each admin_password must be")
        self.plan(self.system(), "must define exactly one")
        self.plan(self.system(admin_password="AaBb123##", admin_password_secret_id="admin"),
                  "must define exactly one")

    def test_additional_pdb_without_inline_name(self):
        extra = {"extra": {"pdb_name": "EXTRA", "pdb_admin_password": "AaBb123##"}}
        self.plan(self.system(admin_password_secret_id="admin", additional_pdbs=extra))
        self.plan(self.system(admin_password_secret_id="admin", additional_pdbs=extra,
                              pdb_name="extra"), "Additional PDB names must")

    def test_backup_options(self):
        options = {
            "auto_backup_window": "SLOT_ONE",
            "auto_full_backup_window": "SLOT_TWELVE",
            "auto_full_backup_day": "SUNDAY",
            "backup_deletion_policy": "DELETE_IMMEDIATELY",
        }
        self.plan(self.system(admin_password_secret_id="admin", db_backup_config=options))
        for field in options:
            with self.subTest(field=field):
                self.plan(self.system(admin_password_secret_id="admin",
                                      db_backup_config={field: "INVALID"}), field + " must be")

    def test_oracle_policy_lookups(self):
        for destination, expected in [
            ({"type": "OBJECT_STORE"}, []),
            ({"type": "DBRS", "dbrs_policy_id": "Gold"}, ["gold"]),
            ({"type": "DBRS", "dbrs_policy_id": "custom"}, []),
        ]:
            with self.subTest(destination=destination):
                self.plan(self.system(admin_password_secret_id="admin",
                                      db_backup_config={"backup_destination_details": destination}),
                          expected_policy_keys=expected)

    def test_destinations(self):
        for destination, error in [
            (None, None),
            ({"type": "OBJECT_STORE"}, None),
            ({"type": "DBRS", "dbrs_policy_id": "gold",
              "backup_retention_policy_on_terminate": "RETAIN_FOR_72_HOURS"}, None),
            ({}, "backup_destination_details.type is required"),
            ({"type": "INVALID"}, "backup_destination_details.type is required"),
            ({"type": "DBRS"}, "requires a non-empty dbrs_policy_id"),
            ({"type": "OBJECT_STORE", "dbrs_policy_id": "gold"}, "dbrs_policy_id must be omitted"),
            ({"type": "OBJECT_STORE", "backup_retention_policy_on_terminate": "INVALID"},
             "backup_retention_policy_on_terminate must be"),
        ]:
            with self.subTest(destination=destination):
                self.plan(self.system(admin_password_secret_id="admin",
                                      db_backup_config={"backup_destination_details": destination}), error)


if __name__ == "__main__":
    unittest.main()
