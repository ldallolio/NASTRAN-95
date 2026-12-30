      PROGRAM NASTRN
      USE, INTRINSIC :: ISO_C_BINDING, ONLY : C_INTPTR_T
      INTEGER(KIND=C_INTPTR_T) LOCFX, LASTAD
      INTEGER(KIND=C_INTPTR_T) IDBBAS, IDBADR, IBASBF
C
      CHARACTER*80    VALUE
      CHARACTER*5     TMP
      INTEGER         SPERLK
      REAL            SYSTM(94)
      COMMON / LSTADD / LASTAD
      COMMON / SYSTEM / ISYSTM(94),SPERLK
      COMMON / SOFDSN / SDSN(10)
      COMMON / LOGOUT / LOUT
      COMMON / RESDIC / IRDICT, IROPEN
      COMMON / ZZZZZZ / IZ(500000000)
      COMMON / DBM    / IDBFRE, IDBDIR, INDBAS, INDCLR, INDCBP
     &,                 NBLOCK, LENALC, IOCODE, IFILEX, NAME,   MAXALC
     &,                 MAXBLK, MAXDSK, IDBLEN, INDDIR
     &,                 NUMOPN, NUMCLS, NUMWRI, NUMREA, LENOPC
     &,                 IDBBAS, IDBADR, IBASBF
      INCLUDE 'NASNAMES.COM'
      CHARACTER*80    SDSN
      EQUIVALENCE    ( ISYSTM, SYSTM )
      LENOPC = 500000000
C
C     SAVE STARTING CPU TIME AND WALL CLOCK TIME IN /SYSTEM/
C
      ISYSTM(18) = 0
      CALL SECOND (SYSTM(18))
      CALL WALTIM (ISYSTM(32))
C
C     EXECUTE NASTRAN SUPER LINK
C
      LEN = 80
      VALUE = ' '
      CALL BTSTRP
C     ==================================================================
C     MEMORY PARTITIONING (OPEN CORE 'OCMEM' + IN-MEMORY DB 'DBMEM')
C     By default, 50% of LENOPC is assigned to Open Core and 50% to the
C     GINO In-Memory Database. Override via OCMEM / DBMEM env vars.
C     ==================================================================
      IOCMEM = 0
      IDBLEN = 0
      VALUE  = ' '
      CALL GETENV ( 'OCMEM', VALUE )
      IF ( VALUE .NE. ' ' ) READ ( VALUE, *, ERR=5, END=5 ) IOCMEM
    5 VALUE  = ' '
      CALL GETENV ( 'DBMEM', VALUE )
      IF ( VALUE .NE. ' ' ) READ ( VALUE, *, ERR=6, END=6 ) IDBLEN
    6 CONTINUE
      IF ( IOCMEM .LE. 0 .AND. IDBLEN .LE. 0 ) THEN
        IOCMEM = LENOPC / 2
        IDBLEN = LENOPC - IOCMEM
      ELSE IF ( IOCMEM .LE. 0 ) THEN
        IF ( IDBLEN .GE. LENOPC ) IDBLEN = LENOPC / 2
        IOCMEM = LENOPC - IDBLEN
      ELSE IF ( IDBLEN .LE. 0 ) THEN
        IF ( IOCMEM .GE. LENOPC ) IOCMEM = LENOPC / 2
        IDBLEN = LENOPC - IOCMEM
      END IF
      IF ( IOCMEM + IDBLEN .GT. LENOPC ) THEN
        WRITE (*,*) 'NOTE: Scaling OCMEM+DBMEM to fit LENOPC=', LENOPC
        IOCMEM = INT((DBLE(IOCMEM)/DBLE(IOCMEM+IDBLEN))*LENOPC)
        IDBLEN = LENOPC - IOCMEM
      END IF
10    CONTINUE
      LASTAD = LOCFX( IZ( IOCMEM ) )
      IF ( IDBLEN .NE. 0 ) IDBADR = LOCFX( IZ( IOCMEM+1 ) )
      LENOPC = IOCMEM
      CALL DBMINT
      LOUT   = 3
      IRDICT = 4
      SPERLK = 1
      ISYSTM(11) = 1
      VALUE = ' '
      CALL GETENV ( 'RFDIR',  RFDIR  )
      VALUE = ' '
      CALL GETENV ( 'DIRCTY', DIRTRY )
      LEN = INDEX( DIRTRY, ' ' ) - 1
      DO 20 I = 1, 89
      IF ( I .LE. 9 ) WRITE ( TMP, 901 ) I
      IF ( I .GT. 9 ) WRITE ( TMP, 902 ) I
901   FORMAT('scr',I1)
902   FORMAT('scr',I2)
      DSNAMES( I ) = DIRTRY(1:LEN)//'/'//TMP
20    CONTINUE
      CALL GETENV ( 'LOGNM', LOG )
      DSNAMES(3) = LOG
      CALL GET_ENVIRONMENT_VARIABLE ( 'OPTPNM', DSNAMES(7) )
      IF ( DSNAMES(7) .EQ. ' ' ) DSNAMES(7) = 'none'
      CALL GETENV ( 'NPTPNM', NPTP )
      DSNAMES(8)  = NPTP
      CALL GETENV ( 'FTN11', OUT11 )
      DSNAMES(11) = OUT11
      CALL GETENV ( 'FTN12', IN12 )
      DSNAMES(12) = IN12
      CALL GETENV ( 'FTN13', VALUE )
      DSNAMES(13) = VALUE
      CALL GETENV ( 'FTN14', VALUE )
      DSNAMES(14) = VALUE
      CALL GETENV ( 'FTN15', VALUE )
      DSNAMES(15) = VALUE
      CALL GETENV ( 'FTN16', VALUE )
      DSNAMES(16) = VALUE
      CALL GETENV ( 'FTN17', VALUE )
      DSNAMES(17) = VALUE
      CALL GETENV ( 'FTN18', VALUE )
      DSNAMES(18) = VALUE
      CALL GETENV ( 'FTN19', VALUE )
      DSNAMES(19) = VALUE
      CALL GETENV ( 'FTN20', VALUE )
      DSNAMES(20) = VALUE
      CALL GETENV ( 'FTN21', VALUE )
      DSNAMES(21) = VALUE
      CALL GETENV ( 'PLTNM', PLOT )
      DSNAMES(10) = PLOT
      CALL GETENV ( 'DICTNM', DIC )
      DSNAMES(4) = DIC
      CALL GETENV ( 'PUNCHNM', PUNCH )
      DSNAMES(1) = PUNCH
      CALL GETENV ( 'SOF1', VALUE )
      SDSN(1) = VALUE
      CALL GETENV ( 'SOF2', VALUE )
      SDSN(2) = VALUE
      CALL GETENV ( 'SOF3', VALUE )
      SDSN(3) = VALUE
      CALL GETENV ( 'SOF4', VALUE )
      SDSN(4) = VALUE
      CALL GETENV ( 'SOF5', VALUE )
      SDSN(5) = VALUE
      CALL GETENV ( 'SOF6', VALUE )
      SDSN(6) = VALUE
      CALL GETENV ( 'SOF7', VALUE )
      SDSN(7) = VALUE
      CALL GETENV ( 'SOF8', VALUE )
      SDSN(8) = VALUE
      CALL GETENV ( 'SOF9', VALUE )
      SDSN(9) = VALUE
      CALL GETENV ( 'SOF10', VALUE )
      SDSN(10) = VALUE
      OPEN (  3, FILE=DSNAMES(3) ,STATUS='UNKNOWN')
      IF ( DSNAMES(11) .NE. 'none' )
     & OPEN ( 11, FILE=DSNAMES(11),STATUS='UNKNOWN')
      IF ( DSNAMES(12) .NE. 'none' )
     & OPEN ( 12, FILE=DSNAMES(12),STATUS='UNKNOWN')
      IF ( DSNAMES(10) .NE. 'none' )
     & OPEN ( 10, FILE=DSNAMES(10),STATUS='UNKNOWN')
      IF ( DSNAMES(4) .NE. 'none' )
     & OPEN ( 4, FILE=DSNAMES(4),STATUS='UNKNOWN')
      IF ( DSNAMES(1) .NE. 'none' )
     & OPEN ( 1, FILE=DSNAMES(1),STATUS='UNKNOWN')
      CALL XSEM00
      STOP
      END
