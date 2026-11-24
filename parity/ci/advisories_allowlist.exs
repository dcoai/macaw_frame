# The dependency advisories parity/ accepts, read by the family's ci/advisories.exs run in
# parity/ by the root's `audit` job (macaw_frame#120, dco-tek/macaw/macaw#214). parity/ is a
# project of its own with its own lock, so it keeps its own list. Each entry is one
# advisory, by an id `mix hex.audit` prints for it, and why it does not apply or can't be
# acted on yet:
#
#   %{advisory: "EEF-CVE-2026-105659", reason: "..."}
#
# An entry the audit no longer reports fails the check. Prefer updating the lock.
[]
