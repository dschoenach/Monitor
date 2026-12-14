MODULE sign_data

 !
 ! Structure to take care of accumulation of data 
 ! for significance test. Might be useful for other things,
 ! who knows?
 !
 ! Ulf Andrae, SMHI, 2010
 !

 USE types
 USE seeps_climatology, ONLY : read_seeps_climatology, clear_seeps_climatology, get_seeps

 IMPLICIT NONE

 SAVE

 INTEGER :: sign_stat_max,          &
            sign_stat_last

 TYPE (sign_type), ALLOCATABLE :: sign_stat(:),all_sign_stat(:)

 LOGICAL :: lall_sign_stat
 INTEGER, ALLOCATABLE :: seeps_index(:)

 CONTAINS

 !
 ! -----------------------------------------------
 !

 SUBROUTINE allocate_sign_data

  USE data, ONLY : nuse_fclen,nexp,nparver,   &
                   nini_hours,ini_hours,      &
                   sdate,stime,edate,etime,   &
                   fcint,lallstat,            &
                   sign_time_diff,ltemp,lsign_test_joint,varprop

  USE functions, ONLY : get_maxtim

  IMPLICIT NONE

  INTEGER :: i,j,n,ii,                   &
             cdate,ctime,wdate,wtime,    &
             sign_time,path_length,status,nseeps
  CHARACTER(LEN=:), ALLOCATABLE :: path

  !
  ! Allocate array for significance statistics
  !

  IF ( sign_time_diff == -1 ) THEN
     sign_time= fcint
  ELSE
     sign_time= sign_time_diff*24
  ENDIF
  ii = get_maxtim(sdate,edate,sign_time)

  ! Determine substepping
  IF ( sign_time < 24 ) THEN
    n = 0
  ELSE
    IF ( fcint > 24 ) CALL abort
    n = nini_hours
    ii = ii * n
  ENDIF

  ALLOCATE(sign_stat(ii))

  IF ( lallstat ) THEN
     ALLOCATE(all_sign_stat(ii))
     lall_sign_stat = .TRUE.
  ELSE
     lall_sign_stat = .FALSE.
  ENDIF

  cdate = sdate
  ctime = 0

  i = 0

  DO 

     IF ( sign_time < 24 ) THEN

        i = i + 1
        ALLOCATE(sign_stat(i)%n(nexp,nuse_fclen,nparver),   &
                 sign_stat(i)%r(nexp,nuse_fclen,nparver))
        sign_stat(i)%date = cdate
        sign_stat(i)%time = ctime
        sign_stat(i)%n    = 0
        sign_stat(i)%r    = 0.

        IF (lall_sign_stat) THEN

           ALLOCATE(all_sign_stat(i)%n(nexp,nuse_fclen,nparver),   &
                    all_sign_stat(i)%r(nexp,nuse_fclen,nparver))
           all_sign_stat(i)%date  = cdate
           all_sign_stat(i)%time  = ctime
           all_sign_stat(i)%n     = 0
           all_sign_stat(i)%r     = 0.

        ENDIF

     ELSE

        DO j=1,n
           i = i + 1
           ALLOCATE(sign_stat(i)%n(nexp,nuse_fclen,nparver),   &
                    sign_stat(i)%r(nexp,nuse_fclen,nparver))
           sign_stat(i)%date = cdate
           sign_stat(i)%time = ini_hours(j)
           sign_stat(i)%n    = 0
           sign_stat(i)%r    = 0.
           IF (lall_sign_stat) THEN
              ALLOCATE(all_sign_stat(i)%n(nexp,nuse_fclen,nparver),   &
                       all_sign_stat(i)%r(nexp,nuse_fclen,nparver))
              all_sign_stat(i)%date = cdate
              all_sign_stat(i)%time = ini_hours(j)
              all_sign_stat(i)%n    = 0
              all_sign_stat(i)%r    = 0.
           ENDIF
        ENDDO

     ENDIF

     CALL adddtg(cdate,ctime*10000,sign_time*3600,wdate,wtime)

     wtime = wtime / 10000
     cdate = wdate
     ctime = wtime

     IF ( cdate > edate ) EXIT

  ENDDO

  sign_stat_max  = i
  sign_stat_last = 1

  IF (.NOT. ltemp .AND. lsign_test_joint .AND. lall_sign_stat) THEN
     CALL GET_ENVIRONMENT_VARIABLE('SCORECARD_STAGE',LENGTH=path_length,STATUS=status)
     IF (status == 0 .AND. path_length > 0) THEN
        CALL GET_ENVIRONMENT_VARIABLE('SCORECARD_SEEPS_CLIMATOLOGY',LENGTH=path_length,STATUS=status)
        IF (status == 0 .AND. path_length > 0) THEN
           nseeps = 0
           ALLOCATE(seeps_index(nparver),SOURCE=0)
           DO j=1,nparver
              SELECT CASE(varprop(j)%id)
              CASE('PE1','PE3','PE6','PE','PE12','PD','PE24')
                 nseeps = nseeps + 1
                 seeps_index(j) = nseeps
              END SELECT
           ENDDO
           IF (nseeps > 0) THEN
              ALLOCATE(CHARACTER(LEN=path_length) :: path)
              CALL GET_ENVIRONMENT_VARIABLE('SCORECARD_SEEPS_CLIMATOLOGY',VALUE=path)
              CALL read_seeps_climatology(path)
              DO j=1,sign_stat_max
                 ALLOCATE(sign_stat(j)%seeps_n(nuse_fclen,nseeps),SOURCE=0)
                 ALLOCATE(all_sign_stat(j)%seeps_n(nuse_fclen,nseeps),SOURCE=0)
                 ALLOCATE(sign_stat(j)%seeps_sum(nexp,nuse_fclen,nseeps),SOURCE=0.)
                 ALLOCATE(all_sign_stat(j)%seeps_sum(nexp,nuse_fclen,nseeps),SOURCE=0.)
              ENDDO
           ENDIF
        ENDIF
     ENDIF
  ENDIF

  RETURN

 END SUBROUTINE allocate_sign_data

 !
 ! --------------------------------------------------------
 ! --------------------------------------------------------
 ! --------------------------------------------------------
 !

 SUBROUTINE add_sign_stat(date,time,ill,ipar,nexp,mdiff, &
                          station,valid_date,valid_hour,observed,forecast)

  ! 
  ! Add significance statistics
  ! 

  USE data, ONLY : varprop
  IMPLICIT NONE

  INTEGER, INTENT(IN) :: date,time,ill,ipar,nexp,station,valid_date,valid_hour

  REAL, INTENT(IN) :: mdiff(nexp),observed,forecast(nexp)

  INTEGER :: i,ii,slot
  REAL :: scores(nexp)

  !--------------------------------------------------------

  !
  ! Find the corresponding date
  !
  
  ii = -1
  DO i=sign_stat_last,sign_stat_max
     IF (sign_stat(i)%date == date .AND.   &
         sign_stat(i)%time == time ) THEN
         ii = i
         EXIT
     ENDIF
  ENDDO

  IF ( ii /= -1 ) THEN

     !
     ! Accumulate RMSE
     !

     sign_stat(ii)%r(:,ill,ipar) = &
     sign_stat(ii)%r(:,ill,ipar) + mdiff(:)**2
     sign_stat(ii)%n(:,ill,ipar) = &
     sign_stat(ii)%n(:,ill,ipar) + 1

     IF (ALLOCATED(seeps_index)) THEN
        slot = seeps_index(ipar)
        IF (slot > 0) THEN
           IF (get_seeps(MOD(valid_date/100,100),station,varprop(ipar)%acc,valid_hour, &
                         observed,forecast,scores)) THEN
              sign_stat(ii)%seeps_sum(:,ill,slot) = sign_stat(ii)%seeps_sum(:,ill,slot) + scores
              sign_stat(ii)%seeps_n(ill,slot) = sign_stat(ii)%seeps_n(ill,slot) + 1
           ENDIF
        ENDIF
     ENDIF

  sign_stat_last = ii
  ENDIF

 END SUBROUTINE add_sign_stat

 !
 ! --------------------------------------------------------
 ! --------------------------------------------------------
 ! --------------------------------------------------------
 !

 SUBROUTINE reset_sign_stat

  IMPLICIT NONE

  INTEGER :: i

  DO i=1,sign_stat_max
     sign_stat(i)%r(:,:,:) = 0.
     sign_stat(i)%n(:,:,:) = 0
     IF (ALLOCATED(sign_stat(i)%seeps_n)) THEN
        sign_stat(i)%seeps_n = 0
        sign_stat(i)%seeps_sum = 0.
     ENDIF
  ENDDO
  
  sign_stat_last = 1

  RETURN

 END SUBROUTINE reset_sign_stat

 !
 ! --------------------------------------------------------
 ! --------------------------------------------------------
 ! --------------------------------------------------------
 !

 SUBROUTINE add_all_sign_stat

  IMPLICIT NONE

  INTEGER :: i

  DO i=1,sign_stat_max
     all_sign_stat(i)%r(:,:,:) = all_sign_stat(i)%r(:,:,:) + sign_stat(i)%r(:,:,:)
     all_sign_stat(i)%n(:,:,:) = all_sign_stat(i)%n(:,:,:) + sign_stat(i)%n(:,:,:)
     IF (ALLOCATED(sign_stat(i)%seeps_n)) THEN
        all_sign_stat(i)%seeps_n = all_sign_stat(i)%seeps_n + sign_stat(i)%seeps_n
        all_sign_stat(i)%seeps_sum = all_sign_stat(i)%seeps_sum + sign_stat(i)%seeps_sum
     ENDIF
  ENDDO
  
  RETURN

 END SUBROUTINE add_all_sign_stat

 !
 ! --------------------------------------------------------
 !

 SUBROUTINE clear_sign_data

    IMPLICIT NONE

    INTEGER :: i

    DO i=1,sign_stat_max
       DEALLOCATE(sign_stat(i)%r,sign_stat(i)%n)
    ENDDO

    DEALLOCATE(sign_stat)


    IF ( lall_sign_stat ) THEN
       DO i=1,sign_stat_max
          DEALLOCATE(all_sign_stat(i)%r,all_sign_stat(i)%n)
       ENDDO

       DEALLOCATE(all_sign_stat)
    ENDIF

    sign_stat_max  = 0
    sign_stat_last = 1

    lall_sign_stat = .FALSE.
    IF (ALLOCATED(seeps_index)) DEALLOCATE(seeps_index)
    CALL clear_seeps_climatology


 END SUBROUTINE clear_sign_data

END MODULE sign_data
