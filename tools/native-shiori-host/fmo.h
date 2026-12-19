// A pipe-owned publisher: EOF also removes the names when the app crashes.
#include <sys/file.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <semaphore.h>
#include <stdio.h>
#include <limits.h>

#define FMO_SIZE 65536

static int publish_fmo(const char *scope) {
    if (strlen(scope) > 6 || strspn(scope, "0123456789") != strlen(scope)) return 64;
    char memory[32], mutex[32], lock[PATH_MAX], directory[PATH_MAX];
    snprintf(memory, sizeof memory, "/utatane_fmo_%u%s%s", getuid(), *scope ? "_" : "", scope);
    snprintf(mutex, sizeof mutex, "/utatane_sem_%u%s%s", getuid(), *scope ? "_" : "", scope);
    size_t n = confstr(_CS_DARWIN_USER_TEMP_DIR, directory, sizeof directory);
    if (!n || n >= sizeof directory ||
        snprintf(lock, sizeof lock, "%s%s.lock", directory, memory) >= (int)sizeof lock) return 1;
    int owner = open(lock, O_CREAT | O_RDWR | O_NOFOLLOW, 0600);
    if (owner < 0 || flock(owner, LOCK_EX | LOCK_NB)) return 1;
    uint8_t header[4], data[FMO_SIZE - 4];
    int32_t size = -1;
    int retry = 0;
reopen:
    // Only the exclusive owner may recover resources from an interrupted publisher.
    shm_unlink(memory);
    sem_unlink(mutex);
    int fd = shm_open(memory, O_CREAT | O_EXCL | O_RDWR, 0600);
    if (fd < 0) return 1;
    uint8_t *map = MAP_FAILED;
    sem_t *sem = SEM_FAILED;
    int result = 1;
    if (ftruncate(fd, FMO_SIZE)) goto finish;
    map = mmap(NULL, FMO_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (map == MAP_FAILED) goto finish;
    put32(map, FMO_SIZE);
    sem = sem_open(mutex, O_CREAT | O_EXCL, 0600, 1);
    if (sem == SEM_FAILED) goto finish;
    while (size >= 0 || transfer(STDIN_FILENO, header, 4, 0)) {
        if (size < 0) {
            size = get32(header);
            if (size < 0 || size >= (int32_t)sizeof data || !transfer(STDIN_FILENO, data, size, 0)) goto finish;
        }
        // A client can exit while holding a POSIX semaphore. Bound the wait.
        for (int i = 0; sem_trywait(sem); ++i) {
            if (errno != EAGAIN && errno != EINTR) goto finish;
            if (i >= 100) {
                // A dead reader cannot post. Retire both objects together while
                // retaining the owner lock and replay this frame exactly once.
                if (retry) goto finish;
                retry = 1;
                result = 2;
                goto finish;
            }
            usleep(1000);
        }
        memcpy(map + 4, data, size);
        memset(map + 4 + size, 0, sizeof data - size);
        if (sem_post(sem)) goto finish;
        size = -1;
        retry = 0;
    }
    result = 0;
finish:
    shm_unlink(memory);
    if (sem != SEM_FAILED) {
        sem_unlink(mutex);
        if (sem_trywait(sem) == 0) {
            memset(map + 4, 0, FMO_SIZE - 4);
            sem_post(sem);
        }
        sem_close(sem);
    }
    if (map != MAP_FAILED) munmap(map, FMO_SIZE);
    close(fd);
    if (result == 2) goto reopen;
    close(owner);
    return result;
}
