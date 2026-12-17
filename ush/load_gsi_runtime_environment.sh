#!/bin/bash
#=======================================================================
# load_gsi_runtime_environment.sh
#
# Purpose:
#   Load the WoFS GSI/EnKF runtime environment on NOAA Ursa.
#
# Usage:
#   source "$HOMEwofs/ush/load_gsi_runtime_environment.sh"
#
# This script does not require GSI or WRF build directories.
#=======================================================================

export HOMEwofs="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

source "$HOMEwofs/versions/gsi.ver" || return 1

#-----------------------------------------------------------------------
# Load modules consistent with the GSI/EnKF build environment.
#-----------------------------------------------------------------------

module purge || return 1

module load "intel-oneapi-compilers/${compiler_version}" || return 1
module load "intel-oneapi-mpi/${mpi_version}" || return 1
module load "hdf5/${hdf5_version}" || return 1
module load "netcdf-c/${netcdf_c_version}" || return 1
module load "netcdf-fortran/${netcdf_fortran_version}" || return 1
module load "parallel-netcdf/${pnetcdf_version}" || return 1
module load "libtirpc/${libtirpc_version}" || return 1
module load "intel-oneapi-mkl/${mkl_version}" || return 1

#-----------------------------------------------------------------------
# Runtime library paths.
#-----------------------------------------------------------------------

NETCDF_C="$(nc-config --prefix)" || return 1

NETCDF_FORTRAN="$(nf-config --prefix)" || return 1

export NETCDF_C NETCDF_FORTRAN

export NETCDF="$NETCDF_C"

export MPI_ROOT="${I_MPI_ROOT:-}"

export LD_LIBRARY_PATH="${NETCDF_FORTRAN}/lib:${NETCDF_C}/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"

#-----------------------------------------------------------------------
# WoFS runtime resources.
#-----------------------------------------------------------------------

export EXECwofs="${EXECwofs:-$HOMEwofs/exec}"

export FIXwofs="$HOMEwofs/fix"

export FIXgsi="$FIXwofs/GSI"

export FIXcrtm="$FIXwofs/CRTM/crtm_coeffs_2.2.3"

export PARMgsi="$HOMEwofs/parm/gsi_enkf"

#-----------------------------------------------------------------------
# Runtime environment summary.
#-----------------------------------------------------------------------

echo "=================================================="
echo " WoFS GSI/EnKF runtime environment"
echo "=================================================="
echo "HOMEwofs       = $HOMEwofs"
echo "EXECwofs       = $EXECwofs"
echo "FIXgsi         = $FIXgsi"
echo "FIXcrtm        = $FIXcrtm"
echo "PARMgsi        = $PARMgsi"
echo "NETCDF_C       = $NETCDF_C"
echo "NETCDF_FORTRAN = $NETCDF_FORTRAN"
echo "MPI_ROOT       = $MPI_ROOT"
echo "=================================================="

module list || return 1

echo "[PASS] GSI/EnKF runtime environment loaded"
