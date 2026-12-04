#! /bin/sh -v

# Define the fortran compiler and options

# LDFLAGS        =  -Wl,-noinhibit-exec
# INC_FLAGS      =  -I/opt/WOFS/LIBRARIES/netcdf/include -L/opt/WOFS/LIBRARIES/netcdf/lib -lnetcdf -lnetcdff
# FFLAGS_DEFAULT =  -fno-second-underscore -fno-range-check -fconvert=big-endian -frecord-marker=4 -ffree-line-length-none
# FC   = gfortran
# FLAGS= $(FFLAGS_DEFAULT) $(INC_FLAGS) $(LDFLAGS)

DEST = update_wrf_bc.exe
MODULES = module_couple_uv.o module_netcdf_interface.o module_timediff.o

all: $(MODULES) $(DEST)

update_wrf_bc.exe:
	${FC} -o update_wrf_bc.exe ${FLAGS} -I../modules update_wrf_bc.f90 module_couple_uv.f90 module_netcdf_interface.f90 module_timediff.f90 ../modules/utilities_mod.f90 ../modules/time_manager_mod.f90 ../modules/null_mpi_utilities_mod.f90

%.o: %.f90
	${FC} ${FLAGS} -I../modules -c $<

.SUFFIXES : .f90  .o

clean:
	/bin/rm -f *.o *.exe *.mod