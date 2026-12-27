/* Angora Kabuk başlatıcısı: python3 ile aynı yorumlayıcı, ayrı bir çalıştırılabilir dosya adıyla.
 * KWin pencere yönetimi protokolünü (küçültme hedefi) yalnız .desktop dosyasında izin isteyen PROGRAMA açar ve programı
 * /proc/<pid>/exe ile tanır. İzin /usr/bin/python3'e verilseydi her Python betiği alırdı; bu dosyayla yalnız kabuk alır. */
#include <Python.h>
#include <malloc.h>
int main(int argc, char **argv) {
  /* glibc her iş parçacığına ayrı bellek havuzu açar (çekirdek × 8'e kadar); kabuğun simge ve görsel yükleyicileri
   * açılışta havuzları şişirip boş bırakıyordu. İki havuz yeter. Ortam değişkeni (MALLOC_ARENA_MAX) kullanılmaz:
   * kabuktan açılan uygulamalara ve oyunlara da geçerdi. Büyük görsel tamponları bitince sisteme döner. */
  mallopt(M_ARENA_MAX, 2);
  mallopt(M_MMAP_THRESHOLD, 1024 * 1024);
  mallopt(M_TRIM_THRESHOLD, 4 * 1024 * 1024);
  return Py_BytesMain(argc, argv);
}
