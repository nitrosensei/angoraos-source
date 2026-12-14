/* angora-yeniden: aygıtı çekirdeğe neden bildirerek yeniden başlatır (busybox reboot neden alamaz).
 *   angora-yeniden recovery|bootloader
 * AngoraOS Mobile sistem initramfs'i, art arda başarısız açılışlardan sonra Angora Kurtarma'yı açmak için kullanır.
 * Önyükleyici (Lenovo/MTK LK) "recovery" nedenini görünce recovery bölümünden açar. */
#include <linux/reboot.h>
#include <sys/syscall.h>
#include <unistd.h>
int main(int argc, char **argv)
{
    sync();
    if (argc > 1)
        syscall(SYS_reboot, LINUX_REBOOT_MAGIC1, LINUX_REBOOT_MAGIC2, LINUX_REBOOT_CMD_RESTART2, argv[1]);
    syscall(SYS_reboot, LINUX_REBOOT_MAGIC1, LINUX_REBOOT_MAGIC2, LINUX_REBOOT_CMD_RESTART, 0);
    return 1;
}
