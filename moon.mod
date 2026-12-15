// APO (Agent PQC Orchestrator) - Trusted Agent Orchestration Framework.
// Module config: https://docs.moonbitlang.com/toolchain/moon/module.html

name = "walkzzz/apo"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://github.com/walkzzz/apo.mbt"

license = "Apache-2.0"

keywords = [ "agent", "orchestration", "multi-agent", "collaboration", "audit" ]

description = "APO trusted agent orchestration framework: multi-agent collaboration with dynamic registry, signed messaging, hash-chained audit, and human escalation."

preferred_target = "native"

import {
  "cc06b/mooncry@0.95.0",
  "moonbitstack/moonrand@0.2.1",
  "moonbit-community/rabbita@0.18.0",
  "moonbit-community/proton@0.11.5",
}
