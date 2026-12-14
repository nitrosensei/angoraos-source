/*
 * angora-windows.efi — AngoraOS açılış menüsünde "Windows" seçilince Windows'u bilgisayarın KENDİ açılışından başlatır.
 *
 * Neden: Windows'u GRUB içinden zincirleme açmak (chainloader bootmgfw.efi) açılış ölçümlerini (TPM PCR 4/7) değiştirir;
 * BitLocker açık bilgisayarda Windows her açılışta kurtarma anahtarı ister. Bu program UEFI'deki "Windows Boot Manager"
 * girdisini bulur, yalnız bir sonraki açılış için seçer (BootNext) ve bilgisayarı yeniden başlatır: Windows, AngoraOS
 * hiç yokmuş gibi açılır, BitLocker ve Windows Hello (parmak izi) etkilenmez. Kalıcı açılış sırasına dokunulmaz.
 *
 * Girdi bulunamazsa hata ile döner; GRUB menü girdisi o zaman eski yolla (bootmgfw.efi) devam eder.
 * Derleme ve imza: distro/build/lxc/guvenli-acilis.sh windows   (gnu-efi; AngoraOS Güvenli Önyükleme anahtarıyla)
 */
#include <efi.h>
#include <efilib.h>

static EFI_GUID GENEL = EFI_GLOBAL_VARIABLE;

static CHAR16 kucuk(CHAR16 c) { return (c >= L'A' && c <= L'Z') ? (CHAR16)(c + 32) : c; }

static BOOLEAN icerir(const CHAR16 *s, const CHAR16 *a) {
    if (!s) return FALSE;
    for (; *s; s++) {
        const CHAR16 *x = s, *y = a;
        while (*x && *y && kucuk(*x) == kucuk(*y)) { x++; y++; }
        if (!*y) return TRUE;
    }
    return FALSE;
}

EFI_STATUS efi_main(EFI_HANDLE gorunt, EFI_SYSTEM_TABLE *st) {
    InitializeLib(gorunt, st);
    UINTN boy = 0;
    UINT16 *sira = LibGetVariableAndSize(L"BootOrder", &GENEL, &boy);
    if (!sira) return EFI_NOT_FOUND;
    EFI_STATUS sonuc = EFI_NOT_FOUND;
    for (UINTN i = 0; i < boy / sizeof(UINT16) && sonuc == EFI_NOT_FOUND; i++) {
        CHAR16 ad[16];
        SPrint(ad, sizeof(ad), L"Boot%04X", sira[i]);
        UINTN vb = 0;
        UINT8 *v = LibGetVariableAndSize(ad, &GENEL, &vb);
        if (!v) continue;
        /* EFI_LOAD_OPTION: UINT32 Attributes, UINT16 FilePathListLength, CHAR16 Description[], EFI_DEVICE_PATH[] */
        if (vb > 8 && (*(UINT32 *)v & LOAD_OPTION_ACTIVE)) {
            UINT16 yolboy = *(UINT16 *)(v + 4);
            CHAR16 *aciklama = (CHAR16 *)(v + 6);
            UINTN n = 0, enfazla = (vb - 6) / sizeof(CHAR16);
            while (n < enfazla && aciklama[n]) n++;
            UINTN yolbas = 6 + (n + 1) * sizeof(CHAR16);
            BOOLEAN windows = FALSE;
            if (n < enfazla && yolbas + yolboy <= vb) {
                CHAR16 *yol = DevicePathToStr((EFI_DEVICE_PATH *)(v + yolbas));
                windows = icerir(yol, L"\\EFI\\Microsoft\\Boot\\bootmgfw.efi");
                if (yol) FreePool(yol);
            }
            if (windows) {
                UINT16 no = sira[i];
                sonuc = uefi_call_wrapper(RT->SetVariable, 5, L"BootNext", &GENEL,
                                          EFI_VARIABLE_NON_VOLATILE | EFI_VARIABLE_BOOTSERVICE_ACCESS |
                                          EFI_VARIABLE_RUNTIME_ACCESS, sizeof(no), &no);
                if (!EFI_ERROR(sonuc)) {
                    Print(L"Windows baslatiliyor...\n");
                    uefi_call_wrapper(BS->Stall, 1, 300000);
                    uefi_call_wrapper(RT->ResetSystem, 4, EfiResetWarm, EFI_SUCCESS, 0, NULL);
                }
            }
        }
        FreePool(v);
    }
    FreePool(sira);
    return EFI_ERROR(sonuc) ? sonuc : EFI_NOT_FOUND;
}
