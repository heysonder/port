// Notes where the engine's own libraries sit in a game's memory, for reading its crash dump afterwards.
//
// A Windows game that crashes writes a dump that lists the Windows programs and libraries it had loaded. D3DMetal and
// the rest of the engine are Mac libraries, which the dump knows nothing of, so a crash inside one of them reads as an
// address in nowhere. PORT_IMAGES names a folder; each game gets a file there, named after its program, with a line
// for every library that isn't part of macOS: where it starts, how long it is, its name. They move at every start.
// so the file is cleared as the game starts and written a few seconds in.
#include <crt_externs.h>
#include <ctype.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/// How much memory an image spans, from its first segment to the end of its last. Zero-page segments don't count.
static uint64_t span(const struct mach_header_64 *image)
{
    const struct load_command *command = (const void *)(image + 1); uint64_t low = UINT64_MAX, high = 0;
    for (uint32_t i = 0; i < image->ncmds; i++, command = (const void *)((const char *)command + command->cmdsize))
    {
        const struct segment_command_64 *segment = (const void *)command;
        if (command->cmd != LC_SEGMENT_64 || !segment->vmsize || !strcmp(segment->segname, "__PAGEZERO")) continue;
        if (segment->vmaddr < low) low = segment->vmaddr;
        if (segment->vmaddr + segment->vmsize > high) high = segment->vmaddr + segment->vmsize;
    }
    return high > low ? high - low : 0;
}

static void *note(void *file)
{
    // Twice more after the first, for what a game loads once it is going. Direct3D comes with its first window.
    for (int wait = 5; wait <= 80; wait *= 4)
    {
        sleep(wait);
        char partial[4200]; snprintf(partial, sizeof(partial), "%s.part", (char *)file);
        FILE *out = fopen(partial, "w");
        if (!out) break;
        for (uint32_t k = 0, count = _dyld_image_count(); k < count; k++)
        {
            const char *path = _dyld_get_image_name(k), *name = path ? strrchr(path, '/') : NULL;
            const struct mach_header_64 *image = (const void *)_dyld_get_image_header(k);
            if (!name || !image || image->magic != MH_MAGIC_64 || !strncmp(path, "/usr/lib/", 9) || !strncmp(path, "/System/", 8)) continue;
            fprintf(out, "%llx %llx %s\n", (unsigned long long)(uintptr_t)image, (unsigned long long)span(image), name + 1);
        }
        fclose(out); rename(partial, file);
    }
    free(file);
    return NULL;
}

__attribute__((constructor)) static void start(void)
{
    const char *folder = getenv("PORT_IMAGES"); int argc = *_NSGetArgc(); char **argv = *_NSGetArgv(); pthread_t thread;
    if (!folder) return;
    // The program is whichever argument ends in ".exe", as Windows names it or as the Mac does.
    for (int i = 1; i < argc; i++)
    {
        size_t length = strlen(argv[i]);
        if (length < 5 || strcasecmp(argv[i] + length - 4, ".exe")) continue;
        const char *name = argv[i] + length;
        while (name > argv[i] && name[-1] != '\\' && name[-1] != '/') name--;
        char *file = malloc(strlen(folder) + strlen(name) + 8); char *at = file + sprintf(file, "%s/", folder);
        for (; *name; name++) *at++ = (char)tolower((unsigned char)*name);
        strcpy(at, ".txt");
        unlink(file);   // the last run's, which says nothing of this one
        if (pthread_create(&thread, NULL, note, file)) free(file); else pthread_detach(thread);
        return;
    }
}
