module null_mpi_utilities_mod
  implicit none
  private

  ! Public subroutines
  public :: initialize_mpi_utilities
  public :: finalize_mpi_utilities
  public :: task_count
  public :: my_task_id

  ! Internal variables
  integer :: task_count = 1
  integer :: my_task_id = 0
  logical :: module_initialized = .false.

contains

  !-------------------------------------------------------
  subroutine initialize_mpi_utilities()
    if (.not. module_initialized) then
      task_count = 1
      my_task_id  = 0
      module_initialized = .true.
    end if
  end subroutine initialize_mpi_utilities
  !-------------------------------------------------------
  subroutine finalize_mpi_utilities(callfinalize, async)
    logical, intent(in) :: callfinalize
    logical, intent(in), optional :: async
    ! Null MPI: nothing to finalize
  end subroutine finalize_mpi_utilities
  !-------------------------------------------------------
  function get_task_count() result(count)
    integer :: count
    count = task_count
  end function get_task_count
  !-------------------------------------------------------
  function get_my_task_id() result(id)
    integer :: id
    id = my_task_id
  end function get_my_task_id
  !-------------------------------------------------------
  ! Null MPI: All other MPI communication routines can be empty stubs
  subroutine send_to(dest_id, srcarray, time, label)
    integer, intent(in) :: dest_id
    real, intent(in) :: srcarray(:)
    ! Unused args
    integer, intent(in), optional :: time
    character(len=*), intent(in), optional :: label
  end subroutine send_to
  !-------------------------------------------------------
  subroutine receive_from(src_id, destarray, time, label)
    integer, intent(in) :: src_id
    real, intent(out) :: destarray(:)
    ! Unused args
    integer, intent(in), optional :: time
    character(len=*), intent(in), optional :: label
  end subroutine receive_from
  !-------------------------------------------------------
  subroutine array_broadcast(array, root)
    real, intent(inout) :: array(:)
    integer, intent(in), optional :: root
  end subroutine array_broadcast
  !-------------------------------------------------------
  subroutine broadcast_send(from, array1)
    integer, intent(in) :: from
    real, intent(in) :: array1(:)
  end subroutine broadcast_send
  !-------------------------------------------------------
  subroutine broadcast_recv(from, array1)
    integer, intent(in) :: from
    real, intent(out) :: array1(:)
  end subroutine broadcast_recv
  !-------------------------------------------------------
  ! Additional utility stubs
  function make_pipe(pipename, exists) result(iunit)
    character(len=*), intent(in) :: pipename
    logical, intent(out) :: exists
    integer :: iunit
    iunit = -1
    exists = .false.
  end function make_pipe
  !-------------------------------------------------------
  subroutine read_pipe(iunit, chardata)
    integer, intent(in) :: iunit
    character(len=*), intent(out) :: chardata
  end subroutine read_pipe
  !-------------------------------------------------------
  subroutine write_pipe(iunit, chardata)
    integer, intent(in) :: iunit
    character(len=*), intent(in) :: chardata
  end subroutine write_pipe
  !-------------------------------------------------------
  function shell_execute(execute_string, serialize) result(rc)
    character(len=*), intent(in) :: execute_string
    logical, intent(in), optional :: serialize
    integer :: rc
    rc = 0
  end function shell_execute
  !-------------------------------------------------------
  subroutine get_from_mean(owner, window, index, x)
    integer, intent(in) :: owner, window, index
    real, intent(out) :: x(:)
  end subroutine get_from_mean
  !-------------------------------------------------------
  subroutine get_from_fwd(owner, window, index, num_rows, x)
    integer, intent(in) :: owner, window, index, num_rows
    real, intent(out) :: x(:,:)
  end subroutine get_from_fwd
!-----------------------------------------------------------------------------
end module null_mpi_utilities_mod

  subroutine exit_all(exit_code)
    integer, intent(in) :: exit_code

! Call exit with the specified code.

   call exit(exit_code)

  end subroutine exit_all




