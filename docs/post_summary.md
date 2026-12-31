# WoFS ensemble summary on Ursa

The POST source is [frdd-wofs-post](https://github.com/MandaChasteen-NOAA/frdd-wofs-post).
The commit is set only in Externals.cfg. After changing it, run
bash sorc/build.sh --post. Keep the upstream template and wofs/conf unchanged.
The workflow snapshots parm/post/run_config.yaml at submission.

## Installation

Use a clean Ursa Bash shell with modules, gcc and gfortran available.
Check out the pinned POST external through Externals.cfg before installation.

From the workflow root run:

    bash sorc/build.sh --post
    bash sorc/build.sh --post-check

The centralized build controller delegates POST installation and validation
to sorc/install_post_python.sh. The existing executable build procedure
remains separate and unchanged.

The installer loads the rdhpcs-conda/25.11.0 module through
modulefiles/ursa_post.lua and versions/post.ver. It creates a workflow-owned
Python 3.10.13 environment under python_env_post.

The installation uses:

- sorc/requirements_post.yml: readable scientific dependency specification.
- sorc/requirements_post_ursa_linux64.lock: validated explicit Conda
  package inventory for Ursa Linux x86-64.
- sorc/requirements_post_pip.txt: Pip package versions.
- sorc/requirements_post_nssl_packages.txt: NSSL packages, by commit.
- A pinned POST external revision and a locally compiled CAPE extension.

The Conda lock contains 273 package builds. MontePython is installed from
the commit in sorc/requirements_post_nssl_packages.txt.
WRF-Python is deliberately excluded to reproduce the reference runtime.

Existing environments are validated and reused without automatically
updating packages. The --post-check option validates an existing
installation without creating a new environment or rebuilding CAPE.

Only successful POST builds advance sorc/.post-install/current.
Keep the Python environment and compiled installation available while
jobs are running. Treat validated installations as immutable.

All POST phases, including independent QC, select the workflow-owned
Python environment regardless of inherited POST_ENV and WOFS_PYTHON.
No personal or external workflow Python environment is required.

For additional runtime and publication fixture tests:

    export HOMEwofs="$PWD"
    export POST_WORK=/absolute/writable/scratch
    bash tests/check_post_cape.sh

    (
        set -eo pipefail
        source ush/activate_post_python.sh --activate
        python tests/check_summary_publication.py
    )

The lock-based installation has been validated on Ursa.
Portability to WCOSS2 and NIMBUS remains to be tested.

## Reviewer run

Set POST_WORK to an absolute writable scratch directory and
FCST_COM_DIR to the absolute CSP FCST root. Each cycle needs exactly
mem01 through mem18, an aggregate receipt (18 or 36 rows), matching member
receipts, history endpoints and five-minute wrfwof files. Keep inputs immutable.
For a scratch-only test with no reference or publication run

    unset POST_COM_DIR POST_REFERENCE POST_REQUIRE_COMPARE
    export SENDCOM=NO KEEPDATA=YES
    bash tests/submit_post_summary.sh 202611021900

Set POST_REFERENCE to a same-cycle summary directory for exact decoded
comparison. Set POST_COM_DIR to the absolute POST destination for publication.
Set POST_REQUIRE_COMPARE=YES together with a reference to require comparison.
Use a fresh destination for each test. Existing cycles are rejected.

The controller submits workflow/shell/post/jwofs_post_summary.sh, which
invokes jobs/JWOFS_POST_SUMMARY. Each task checks assigned headers and writes
private YAML. scripts/exwofs_post_summary.sh activates POST and invokes
ush/post_summary.py. It filters the pinned summary task list in memory.
Recheck the filter when updating upstream. No separate preparation job runs.

Hourly starts use six tasks and 73 products. Half-hour starts use three
tasks and 37 products. Task zero includes initialization and 12 leads.
Remaining tasks each cover 12 more leads. The default worker counts are
13 and 12, capped by CPUs per task. Set POST_ACCOUNT, POST_PARTITION,
POST_QOS, POST_CPUS, POST_MEM and POST_TIME to override wofs, u1-compute,
batch, 16 CPUs, 192G and 30 minutes.

The integrated SUMMARY job uses one CPU, 24G memory and
a 60-minute time limit. POST_SUMMARY_MEM and POST_SUMMARY_TIME
override these resources.

SENDCOM=YES enables publication and is the default.
KEEPDATA=NO removes temporary products after successful
publication. Scratch-only runs retain their products.

Read POST_WORK/latest_summary_YYYYMMDDHHMM.txt for the run directory.
Inspect hour.id, summary.id and the corresponding logs.

The integrated SUMMARY job runs finalization, optional numerical
comparison and COM publication sequentially after all hourly tasks
complete successfully.

Finalization checks names and basic headers and hard-links files
under POST in the run directory. Publication verifies independent
copies with SHA-256 and atomically renames the staged directory into
POST_COM_DIR/YYYYMMDD/summary_files/HHMM.

Wait for summary_complete.json before consuming products.
The SUMMARY receipt records the cycle, POST commit, file count, source,
optional comparison results and product checksums.

See [integrated workflow validation](post_workflow_validation.md)
for the final production acceptance and performance results.

See [validation](post_summary_validation.md) for scope and limitations.
