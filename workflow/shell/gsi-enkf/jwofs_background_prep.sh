#!/bin/bash --login
#SBATCH --job-name=wofs_background_prep
# Resources are resolved from DOMAIN_SETUP by the submitter.
set -euo pipefail
: "${HOMEwofs:?}"
[[ $# == 2 ]] || { echo "Usage: $0 RUNTIME_CONFIG ANALYSIS_TIME" >&2; exit 1; }
exec "$HOMEwofs/jobs/JWOFS_BACKGROUND_PREP" "$@"
