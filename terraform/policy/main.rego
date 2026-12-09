package main

import rego.v1

allowed_offerings := {"Small", "Medium"}

sensitive_vars := {"api_key", "secret_key"}

# Rule 1: Every CloudStack VM must set expunge = true to reclaim quota cleanly on destroy
deny contains msg if {
	instances := object.get(object.get(input, "resource", {}), "cloudstack_instance", {})
	some name, configs in instances
	some cfg in configs
	not cfg.expunge == true
	msg := sprintf("cloudstack_instance.%s must set expunge = true", [name])
}

# Rule 2: Every CloudStack VM must bootstrap user_data (SSH key & sshd hardening)
deny contains msg if {
	instances := object.get(object.get(input, "resource", {}), "cloudstack_instance", {})
	some name, configs in instances
	some cfg in configs
	not cfg.user_data
	msg := sprintf("cloudstack_instance.%s must configure user_data for cloud-init SSH hardening", [name])
}

# Rule 3: Cost guardrail - offering variables must stay within allowed Solid Cloud tiers (Small, Medium)
deny contains msg if {
	vars := object.get(input, "variable", {})
	some vname in {"small_offering", "medium_offering"}
	configs := object.get(vars, vname, [])
	some cfg in configs
	default_val := object.get(cfg, "default", "")
	default_val != ""
	not default_val in allowed_offerings
	msg := sprintf("variable.%s default '%s' exceeds allowed offerings (Small, Medium)", [vname, default_val])
}

# Rule 4: Sensitive credential variables must set sensitive = true and never hardcode defaults
deny contains msg if {
	vars := object.get(input, "variable", {})
	some vname in sensitive_vars
	configs := object.get(vars, vname, [])
	some cfg in configs
	not cfg.sensitive == true
	msg := sprintf("variable.%s must set sensitive = true", [vname])
}

deny contains msg if {
	vars := object.get(input, "variable", {})
	some vname in sensitive_vars
	configs := object.get(vars, vname, [])
	some cfg in configs
	object.get(cfg, "default", null) != null
	msg := sprintf("variable.%s must not define a hardcoded default value", [vname])
}
