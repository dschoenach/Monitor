MODULE seeps_climatology

 USE, INTRINSIC :: iso_fortran_env, ONLY : int64, iostat_end
 USE, INTRINSIC :: ieee_arithmetic, ONLY : ieee_is_finite
 IMPLICIT NONE
 PRIVATE
 PUBLIC :: read_seeps_climatology, clear_seeps_climatology, get_seeps

 TYPE :: climate_entry
    INTEGER(int64) :: key
    REAL :: dry, heavy, p_dry
 END TYPE climate_entry
 TYPE(climate_entry), ALLOCATABLE :: climate(:)

CONTAINS

 FUNCTION climate_key(month,station,hours,hour) RESULT(key)
  INTEGER, INTENT(IN) :: month,station,hours,hour
  INTEGER(int64) :: key

  key = (((INT(month,int64)*100000000 + station)*25 + hours)*24 + hour)
 END FUNCTION climate_key

 SUBROUTINE read_seeps_climatology(path)
  CHARACTER(LEN=*), INTENT(IN) :: path
  CHARACTER(LEN=512) :: line
  INTEGER :: unit,ios,n,i,month,station,hours,hour,samples
  REAL :: dry,heavy,p_dry

  OPEN(NEWUNIT=unit,FILE=path,STATUS='OLD',ACTION='READ',IOSTAT=ios)
  IF (ios /= 0) THEN
     WRITE(6,*) 'Could not open SEEPS climatology: ',path
     STOP 1
  ENDIF
  n = 0
  DO
     READ(unit,'(A)',IOSTAT=ios) line
     IF (ios == iostat_end) EXIT
     IF (ios /= 0) EXIT
     IF (line == '' .OR. line(1:1) == '#') CYCLE
     n = n + 1
  ENDDO
  IF (ios /= iostat_end .OR. n == 0) THEN
     WRITE(6,*) 'Could not read SEEPS climatology: ',path
     STOP 1
  ENDIF
  REWIND(unit)
  ALLOCATE(climate(n))
  i = 0
  DO
     READ(unit,'(A)',IOSTAT=ios) line
     IF (ios == iostat_end .AND. i == n) EXIT
     IF (ios /= 0) EXIT
     IF (line == '' .OR. line(1:1) == '#') CYCLE
     IF (i == n) EXIT
     READ(line,*,IOSTAT=ios) month,station,hours,hour,dry,heavy,p_dry,samples
     IF (ios /= 0) EXIT
     IF (month < 1 .OR. month > 12 .OR. station <= 0 .OR. station >= 100000000 .OR. &
         .NOT. ANY(hours == [1,3,6,12,24]) .OR. hour < 0 .OR. hour > 23 .OR. samples < 2) EXIT
     IF (.NOT. ALL(ieee_is_finite([dry,heavy,p_dry]))) EXIT
     IF (dry <= 0. .OR. heavy < dry .OR. p_dry < 0.10 .OR. p_dry > 0.85) EXIT
     i = i + 1
     climate(i) = climate_entry(climate_key(month,station,hours,hour),dry,heavy,p_dry)
     IF (i > 1) THEN
        IF (climate(i)%key <= climate(i-1)%key) EXIT
     ENDIF
  ENDDO
  CLOSE(unit)
  IF (ios /= iostat_end .OR. i /= n) THEN
     WRITE(6,*) 'Invalid or unsorted SEEPS climatology near row ',i,': ',path
     STOP 1
  ENDIF
  WRITE(6,*) 'Loaded ',n,' SEEPS climatology rows from ',path
 END SUBROUTINE read_seeps_climatology

 SUBROUTINE clear_seeps_climatology
  IF (ALLOCATED(climate)) DEALLOCATE(climate)
 END SUBROUTINE clear_seeps_climatology

 INTEGER FUNCTION category(amount,dry,heavy)
  REAL, INTENT(IN) :: amount,dry,heavy

  category = 2
  IF (amount < dry) category = 1
  IF (amount > heavy) category = 3
 END FUNCTION category

 LOGICAL FUNCTION get_seeps(month,station,hours,hour,observed,forecast,scores) RESULT(found)
  INTEGER, INTENT(IN) :: month,station,hours,hour
  REAL, INTENT(IN) :: observed,forecast(:)
  REAL, INTENT(OUT) :: scores(:)
  INTEGER(int64) :: key
  INTEGER :: left,right,i,j,observation_category
  REAL :: dry,heavy,p1,p3,penalty(3,3)

  found = .FALSE.
  IF (.NOT. ieee_is_finite(observed) .OR. observed < 0.) RETURN
  IF (.NOT. ALL(ieee_is_finite(forecast))) RETURN
  key = climate_key(month,station,hours,hour)
  left = 1
  right = SIZE(climate)
  DO WHILE (left <= right)
     i = left + (right-left)/2
     IF (climate(i)%key == key) THEN
        found = .TRUE.
        EXIT
     ELSEIF (climate(i)%key < key) THEN
        left = i + 1
     ELSE
        right = i - 1
     ENDIF
  ENDDO
  IF (.NOT. found) RETURN

  dry = climate(i)%dry
  heavy = climate(i)%heavy
  p1 = climate(i)%p_dry
  p3 = (1.-p1)/3.
  ! Rodwell et al. (2010), Eq. 15. Columns are observed categories.
  penalty(:,1) = [0.,1./p1,1./p1 + 1./(1.-p3)]/2.
  penalty(:,2) = [1./(1.-p1),0.,1./(1.-p3)]/2.
  penalty(:,3) = [1./(1.-p1) + 1./p3,1./p3,0.]/2.
  observation_category = category(observed,dry,heavy)
  DO j=1,SIZE(forecast)
     scores(j) = penalty(category(forecast(j),dry,heavy),observation_category)
  ENDDO
 END FUNCTION get_seeps

END MODULE seeps_climatology
