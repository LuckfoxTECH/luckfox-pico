// Copyright 2024 Rockchip Electronics Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#ifndef __SMART_DOOR_RUNTIME_H__
#define __SMART_DOOR_RUNTIME_H__

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Runtime feature switches shared by the smart_door modules.
 *
 * The fastboot product family ships several sensors (mis5001, mia1321, ...)
 * and two VI/VENC channel-0 layouts (with or without fastboot_server in
 * front). One binary serves all of them, so the differences are resolved at
 * runtime instead of at compile time:
 *
 *   SMART_DOOR_VIDEO_CHN0_WORKING env / rkuvc.ini
 *       [video.source] video_chn0_working
 *       channel 0 (VI/VENC) is owned by another process, so smart_door must
 *       leave it alone. Default: -1 = auto, 1 when fastboot_server runs.
 */

/* Return 1 when VI/VENC channel 0 belongs to another process. */
int smart_door_video_chn0_working(void);

#ifdef __cplusplus
}
#endif

#endif /* __SMART_DOOR_RUNTIME_H__ */
