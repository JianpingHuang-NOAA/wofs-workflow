! DART software - Copyright 2004 - 2013 UCAR. This open source software is
! provided by UCAR, "as is", without charge, subject to all terms of use at
! http://www.image.ucar.edu/DAReS/DART/DART_download
!
! $Id: grid_refl_obs.f90 6256 2013-06-12 16:19:10Z thoar $

PROGRAM grid_refl_obs_gsi

! Extract reflectivity obs from a DART obs_seq.out file and compute the coordinates of
! these observations on a WRF grid (mass grid points).
!
! David Dowell 26 June 2007
!
! input parameters from command line:
! (1) obs_seq_file  -- path name gsi prior obs.nc file
! (2) refl_min      -- minimum reflectivity threshold for processing observation
! (3) refl_innov    -- Reflectivity difference between prior and obs to apply AN (TAJ)
! (4) wrf_file      -- path name of WRF netcdf file
!
! output:
! (1) text file 

use        types_mod, only : r8, missing_r8, gravity
use        map_utils, only : proj_info, map_init, map_set, latlon_to_ij, &
                             PROJ_LATLON, PROJ_MERC, PROJ_LC, PROJ_PS, &
                             ij_to_latlon, gridwind_to_truewind


use    netcdf
use    f2kcli

implicit none

! command-line parameters
character(len=129) :: obs_seq_file
real(r8)           :: refl_min
real(r8)           :: innov_thresh
character(len=129) :: wrf_file

! local variables
integer :: num_obs, max_num_obs
integer :: num_obs_in_time_period
integer :: num_refl_obs
integer :: num_refl_obs_in_domain
real(r8) :: ob_value_prior, innovation

!OBS FILE STUFF
real(r8), allocatable :: olat(:)
real(r8), allocatable :: olon(:)
real(r8), allocatable :: oheight(:)
real(r8), allocatable :: ob_value(:)
!integer, allocatable :: okind(:)
!integer, allocatable :: vert_coord(:)
character(len=64), allocatable :: obsname(:)

! WRF FILE STUFF
real(r8), allocatable :: lat(:,:)               ! latitude at mass grid points (deg)
real(r8), allocatable :: lon(:,:)               ! longitude at mass grid points (deg)
real(r8), allocatable :: phb(:,:,:)             ! base-state geopotential (m^2 s^-2)
real(r8), allocatable :: ht(:,:,:)              ! height MSL of mass grid points (m)
real(r8), allocatable :: wrf_dbz(:,:,:)

type(proj_info) :: proj                         ! map projection info.
integer, parameter :: map_sphere = 0, map_lambert = 1, map_polar_stereo = 2, map_mercator = 3
integer map_proj, proj_code
real(r8) :: dx
real(r8) :: stdlon,truelat1,truelat2
real(r8) :: iloc, jloc, kloc

real(r8), allocatable :: refl_ob(:,:,:)         ! gridded reflectivity observations (dBZ)

integer               :: bt, sn, we             ! WRF grid dimensions

character(len = 150) :: msgstring
integer               :: i, j, k, o


! netcdf stuff
integer :: var_id, ncid, ierr, nstatus
character(len=80) :: varname

integer :: ovar_id, oncid, oierr
character(len=80) :: ovarname

! f2kcli stuff
integer :: status, length
character(len=120) :: string



! Get command-line parameters, using the F2KCLI interface.  See f2kcli.f90 for details.

if( COMMAND_ARGUMENT_COUNT() .ne. 4 ) then
  print*, 'INCORRECT # OF ARGUMENTS ON COMMAND LINE:  ', COMMAND_ARGUMENT_COUNT()
  call exit(1)
else

  call GET_COMMAND_ARGUMENT(1,obs_seq_file,length,status)
  print*, 'obs_seq_file: ', obs_seq_file
  if( status .ne. 0 ) then
    print*, 'obs_seq_file NOT RETRIEVED FROM COMMAND LINE:  ', status
    call exit(1)
  endif

  call GET_COMMAND_ARGUMENT(2,string,length,status)
  if( status .ne. 0 ) then
    print*,  'refl_min NOT RETRIEVED FROM COMMAND LINE:  ', status
    call exit(1)
  else
    read(string,*) refl_min
  endif

  call GET_COMMAND_ARGUMENT(3,string,length,status)
  if( status .ne. 0 ) then
    print*,  'refl_innov NOT RETRIEVED FROM COMMAND LINE:  ', status
    call exit(1)
  else
    read(string,*) innov_thresh
  endif

  call GET_COMMAND_ARGUMENT(4,wrf_file,length,status)
  if( status .ne. 0 ) then
    print*, 'wrf_file NOT RETRIEVED FROM COMMAND LINE:  ', status
    call exit(1)
  endif

endif


! Read observations from obs netcdf file
nstatus = nf90_open(obs_seq_file, NF90_NOWRITE, oncid) 

nstatus = nf90_inq_dimid(oncid, "index", ovar_id) 
!call check ( nf90_inquire_dimension(oncid, ovar_id, ovarname, num_obs) )
nstatus = nf90_inquire_dimension(oncid, ovar_id, len = num_obs) 

print*, oncid, ovar_id, num_obs

allocate(olat(num_obs))
allocate(olon(num_obs))
allocate(oheight(num_obs))
allocate(ob_value(num_obs))
!allocate(okind(num_obs))
allocate(obsname(num_obs))
!allocate(vert_coord(num_obs))

! observation kind: refl = 33 or 41 usually 
!call check ( nf90_inq_varid(oncid, 'kind', ovar_id))
!call check ( nf90_get_var(oncid, ovar_id, okind, start = (/ 1 /)))

! observation name
!call check ( nf90_inq_varid(oncid, 'name', ovar_id))
!call check ( nf90_get_var(oncid, ovar_id, obsname, start = (/ 1 /)))

! observation lat
call check ( nf90_inq_varid(oncid, 'lat', ovar_id))
call check ( nf90_get_var(oncid, ovar_id, olat, start = (/ 1 /)))

! observation lon
call check ( nf90_inq_varid(oncid, 'lon', ovar_id))
call check ( nf90_get_var(oncid, ovar_id, olon, start = (/ 1 /)))

! observation height (meters) (vert = 3)
call check ( nf90_inq_varid(oncid, 'height', ovar_id))
call check ( nf90_get_var(oncid, ovar_id, oheight, start = (/ 1 /)))

! vertical obs type
!call check ( nf90_inq_varid(oncid, 'vert_coord', ovar_id))
!call check ( nf90_get_var(oncid, ovar_id, vert_coord, start = (/ 1 /)))

! Observation value
call check ( nf90_inq_varid(oncid, 'value', ovar_id))
call check ( nf90_get_var(oncid, ovar_id, ob_value, start = (/ 1 /)))

oierr = NF90_close(oncid)

print*, 'num_obs = ', num_obs




! Open WRF file and obtain grid dimensions.

call check ( nf90_open(wrf_file, NF90_NOWRITE, ncid) )

call check ( nf90_inq_dimid(ncid, 'bottom_top', var_id) )
call check ( nf90_inquire_dimension(ncid, var_id, varname, bt) )

call check ( nf90_inq_dimid(ncid, 'south_north', var_id) )
call check ( nf90_inquire_dimension(ncid, var_id, varname, sn) )

call check ( nf90_inq_dimid(ncid, 'west_east', var_id) )
call check ( nf90_inquire_dimension(ncid, var_id, varname, we) )

call check( nf90_get_att(ncid, nf90_global, 'MAP_PROJ', map_proj) )
call check( nf90_get_att(ncid, nf90_global, 'DX', dx) )
call check( nf90_get_att(ncid, nf90_global, 'TRUELAT1', truelat1) )
call check( nf90_get_att(ncid, nf90_global, 'TRUELAT2', truelat2) )
call check( nf90_get_att(ncid, nf90_global, 'STAND_LON', stdlon) )

! Allocate arrays.

allocate(lat(we,sn))
allocate(lon(we,sn))
allocate(phb(we,sn,bt+1))
allocate(ht(we,sn,bt))
allocate(wrf_dbz(we,sn,bt))
allocate(refl_ob(we,sn,bt))

refl_ob(:,:,:) = missing_r8


! Read WRF grid information.

call check ( nf90_inq_varid(ncid, 'XLAT', var_id))
call check ( nf90_get_var(ncid, var_id, lat, start = (/ 1, 1, 1/)))

call check ( nf90_inq_varid(ncid, 'XLONG', var_id))
call check ( nf90_get_var(ncid, var_id, lon, start = (/ 1, 1, 1/)))

call check ( nf90_inq_varid(ncid, 'PHB', var_id))
call check ( nf90_get_var(ncid, var_id, phb, start = (/ 1, 1, 1, 1/)))

call check ( nf90_inq_varid(ncid, 'REFL_10CM', var_id))
call check ( nf90_get_var(ncid, var_id, wrf_dbz, start = (/ 1, 1, 1, 1/)))

ierr = NF90_close(ncid)


! Set up map projection structure.

call map_init(proj)
if(map_proj == map_sphere) then
  proj_code = PROJ_LATLON
elseif(map_proj == map_lambert) then
  proj_code = PROJ_LC
elseif(map_proj == map_polar_stereo) then
  proj_code = PROJ_PS
elseif(map_proj == map_mercator) then
  proj_code = PROJ_MERC
endif

!call map_set(proj_code,lat(1,1),lon(1,1), &
!             1.0_r8,1.0_r8,dx,stdlon,truelat1,truelat2,proj)
call map_set(proj_code=proj_code, proj=proj, lat1=lat(1,1), lon1=lon(1,1), &
             knowni=1.0_r8, knownj=1.0_r8, dx=dx, stdlon=stdlon, truelat1=truelat1, truelat2=truelat2)

! Compute height (m MSL) of each grid point.

do k=1, bt
  do j=1, sn
    do i=1, we
      ht(i,j,k) = ( phb(i,j,k) + phb(i,j,k+1) ) / (2.0_r8*gravity)
    enddo
  enddo
enddo

! Make sure longitudes are in the range from 0 to 360.

do j=1, sn
  do i=1, we
    do while (lon(i,j) < 0.0_r8)
      lon(i,j) = lon(i,j) + 360.0_r8
    end do
    do while (lon(i,j) > 360.0_r8)
      lon(i,j) = lon(i,j) - 360.0_r8
    end do    
  enddo
enddo


! Process observations, assigning to grid points any reflectivity observations that lie within
! the domain

num_refl_obs = 0
num_refl_obs_in_domain = 0

!innov_thresh = 10.0
print *, 'using innovation threshold of ', innov_thresh

do o = 1, num_obs

!  if (vert_coord(o) == 3) then
!  if ( (obsname(o) == "REFLECTIVITY" ) .and. (vert_coord(o) == 3) ) then
!   if ( (okind(o) == 41 ) .and. (vert_coord(o) == 3) ) then  
    num_refl_obs = num_refl_obs + 1

!   xyz_loc(1) is longitude,  xyz_loc(2) is latitude,  xyz_loc(3) is height

    call latlon_to_ij(proj,olat(o),olon(o),iloc,jloc)
    !if ( (iloc >= 1 .and. iloc <= we .and. jloc >= 1 .and. jloc <= sn) ) then
    if ( (iloc >= 10 .and. iloc <= we-9 .and. jloc >= 10 .and. jloc <= sn-9) ) then

     !print*, iloc, jloc, olat(o), olon(o), sn, we

      i = nint(iloc)
      j = nint(jloc)
      
      kloc = 0.0
      do k=1, bt-1
        if ( (oheight(o).ge.ht(i,j,k)) .and. (oheight(o).le.ht(i,j,k+1)) ) then
          kloc = real(k) + (oheight(o)-ht(i,j,k)) / (ht(i,j,k+1)-ht(i,j,k))
        endif
      enddo
      k = nint(kloc)

      if (k.ne.0) then

        num_refl_obs_in_domain = num_refl_obs_in_domain + 1
        ob_value_prior = wrf_dbz(i,j,k)

        if ( (refl_ob(i,j,k).eq.missing_r8) .or. (ob_value(1).gt.refl_ob(i,j,k)) ) then

          ! RAS: added innovation check
!          innovation = abs(ob_value(1) - ob_value_prior(1))
          innovation = ob_value(o) - ob_value_prior
          if ( (innovation .gt. innov_thresh) ) then
              refl_ob(i,j,k) = ob_value(o)
          endif

        endif

      endif

    endif

  !end if       ! if (obs_kind_ind == RADAR_REFLECTIVITY)

enddo        ! do o = 1, num_obs_in_time_period

print*, 'number of reflectivity observations in time period = ', num_refl_obs
print*, 'number of reflectivity observations in time period and domain = ', num_refl_obs_in_domain


! Output gridded reflectivity values that exceed threshold.

open(unit=11, file='refl_obs.txt', status='unknown')
do k=1, bt
  do j=1, sn
    do i=1, we
      if ( (refl_ob(i,j,k).ne.missing_r8) .and. (refl_ob(i,j,k).gt.refl_min) ) then
        write(11,*) i, j, k, refl_ob(i,j,k)
      endif
    enddo
  enddo
enddo
close(11)


! Deallocate arrays.

deallocate(lat)
deallocate(lon)
deallocate(phb)
deallocate(ht)
deallocate(refl_ob)
deallocate(wrf_dbz)

deallocate(olat)
deallocate(olon)
deallocate(oheight)
deallocate(ob_value)
deallocate(obsname)
!deallocate(vert_coord)
!deallocate(okind)

print*, 'Ending grid_refl'

contains

  ! Internal subroutine - checks error status after each netcdf, prints 
  !                       text message each time an error code is returned. 
  subroutine check(istatus)
    integer, intent ( in) :: istatus 
    if(istatus /= nf90_noerr)  print*, 'YOU SCREWED UP...FIX ME'
  end subroutine check

END PROGRAM grid_refl_obs_gsi
