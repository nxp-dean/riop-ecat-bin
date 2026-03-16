@ECHO OFF
SETLOCAL ENABLEDELAYEDEXPANSION

SET image="riop_M33LEADER_Debug.bin"
SET image_size=

SET flash_addr=0x38000000
SET fcb_offset=0x400
set container_offset=0x1000

SET program_fuse=1
SET com_baud=115200

SET mode_com_text="Status for device COM"
SET mode_com_text_pat="tokens=4 delims=: "
SET bl_val_text="Response status = 0 (0x0) Success."
SET bl_ver_text="Current Version = "
SET bl_ver_text_pat="tokens=4 delims= "
SET fl_ver=K2.8.0
SET fuse_val_text="Response word 2 = "
SET fuse_val_text_pat="tokens=6 delims=() "

REM Find the image size
FOR /F %%i in ('DIR /B ^| FINDSTR /I %image%') do (
    SET image_size=%%~zi
)

REM Calculate the required flash erase size
SET /A image_and_container_offset_size= image_size + container_offset
SET /A erase_size= image_and_container_offset_size "&" 0xFFFF0000
SET /A image_and_container_offset_size_mod= image_and_container_offset_size "&" 0xFFFF
IF image_and_container_offset_size_mod NEQ 0 SET /A erase_size += 0x10000

REM Calculate the image write address
SET /A container_addr= flash_addr + container_offset

REM Check there're COM ports
MODE | FINDSTR /I /C:%mode_com_text% 1>NUL
IF %ERRORLEVEL% NEQ 0 (
    ECHO No COM port is found.
    PAUSE & EXIT /B -1
)

FOR /F %mode_com_text_pat% %%p in ('MODE ^| FINDSTR /I /C:%mode_com_text%') do (
    SET com_port=%%p
    ECHO. & ECHO -----------------------------------
    ECHO Found !com_port!

    REM Get bootloader property...
    ECHO. & ECHO Trying getting bootloader property from !com_port!...
    blhost -p !com_port!,%com_baud% -- get-property 1 > tmp
    FOR /F %%a in ('FINDSTR /I /C:%bl_val_text% tmp') do (
        ECHO Found bootloader from !com_port!.

        REM Check if the flashloader is loaded
        FOR /F %bl_ver_text_pat% %%b in ('FINDSTR /I /C:%bl_ver_text% tmp') do (
            ECHO. & ECHO Bootloader version: %%b.
            IF %%b EQU %fl_ver% (
                ECHO. & ECHO Found flashloader.
            ) ELSE (
                ECHO. & ECHO Loading flashloader...
                blhost -p !com_port!,%com_baud% -- load-image flashloader.bin
            )
        )

        REM Check BOOT_CFG1 fuse value, and program the fuse word if it's 0.
        IF %program_fuse% EQU 1 (
            ECHO. & ECHO Checking BOOT_CFG1 fuse value...
            blhost -p !com_port!,%com_baud% -- efuse-read-once 25 > tmp
            FOR /F %fuse_val_text_pat% %%f in ('FINDSTR /I /C:%fuse_val_text% tmp') do (
                ECHO Fuse value: %%f
                IF %%f EQU 0x0 (
                    ECHO Programming fuse word...
                    blhost -p !com_port!,%com_baud% -- efuse-program-once 25 00000080
                    ECHO Program fuse word done.
                ) ELSE (
                    ECHO The fuse word has been programmed before.
                )
            )
        )

        REM Configure memory for Octal NOR
        ECHO. & ECHO Configuring memory...
        blhost -p !com_port!,%com_baud% -- fill-memory 0x30520000 4 0xC1403005
        blhost -p !com_port!,%com_baud% -- fill-memory 0x30520004 4 0x20000000
        blhost -p !com_port!,%com_baud% -- configure-memory 9 0x30520000

        REM Erase flash
        ECHO. & ECHO Erasing flash...
        blhost -p !com_port!,%com_baud% -- flash-erase-region %flash_addr% %erase_size%

        REM add FCB
        ECHO. & ECHO Adding FCB...
        blhost -p !com_port!,%com_baud% -- fill-memory 0x30520000 4 0xf000000f word
        blhost -p !com_port!,%com_baud% -- configure-memory 9 0x30520000

        REM Load image
        ECHO. & ECHO Loading image into flash...
        blhost -p !com_port!,%com_baud% -- write-memory %container_addr% %image%
    )
)

DEL tmp 1>NUL 2>NUL
ECHO. & ECHO Script is end.
PAUSE
