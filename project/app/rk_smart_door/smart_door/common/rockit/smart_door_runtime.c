// Copyright 2024 Rockchip Electronics Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#include "param.h"
#include "smart_door_runtime.h"

/* "1"/"on"/"true"/"yes" -> 1, "0"/"off"/"false"/"no" -> 0, else -1 */
static int parse_bool(const char *s)
{
    if (!s || !s[0])
        return -1;

    if (!strcmp(s, "1") || !strcasecmp(s, "on") ||
        !strcasecmp(s, "true") || !strcasecmp(s, "yes"))
        return 1;

    if (!strcmp(s, "0") || !strcasecmp(s, "off") ||
        !strcasecmp(s, "false") || !strcasecmp(s, "no"))
        return 0;

    return -1;
}

static int ini_get_int(const char *entry, int def)
{
    /* rk_param_init() may not have run yet */
    if (!g_ini_d_)
        return def;

    return rk_param_get_int(entry, def);
}

/* Cheap /proc scan, no dependency on pidof/ps being present. */
static int process_is_running(const char *name)
{
    DIR *dir;
    struct dirent *ent;
    char path[64];
    char comm[32];
    size_t len;
    FILE *fp;
    int found = 0;

    dir = opendir("/proc");
    if (!dir)
        return 0;

    while ((ent = readdir(dir)) != NULL) {
        if (ent->d_name[0] < '0' || ent->d_name[0] > '9')
            continue;

        snprintf(path, sizeof(path), "/proc/%s/comm", ent->d_name);
        fp = fopen(path, "r");
        if (!fp)
            continue;

        if (fgets(comm, sizeof(comm), fp)) {
            len = strlen(comm);
            while (len > 0 && (comm[len - 1] == '\n' || comm[len - 1] == '\r'))
                comm[--len] = '\0';
            if (!strcmp(comm, name)) {
                fclose(fp);
                found = 1;
                break;
            }
        }
        fclose(fp);
    }

    closedir(dir);
    return found;
}

int smart_door_video_chn0_working(void)
{
    int ret;

    ret = parse_bool(getenv("SMART_DOOR_VIDEO_CHN0_WORKING"));
    if (ret >= 0)
        return ret;

    /* -1 = auto: channel 0 belongs to fastboot_server while it runs */
    ret = ini_get_int("video.source:video_chn0_working", -1);
    if (ret >= 0)
        return ret ? 1 : 0;

    return process_is_running("fastboot_server");
}
