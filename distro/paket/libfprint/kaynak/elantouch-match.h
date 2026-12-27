/*
 * Small-area touch matcher for ElanTech square sensors
 * Copyright (C) 2026 NitroByte (AngoraOS)
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 */
#pragma once
#include <stdint.h>

#define ET_EDGE 80
#define ET_SIZE (ET_EDGE * ET_EDGE)

typedef struct _EtProbe EtProbe;

typedef struct
{
  float score;                  /* correlation * overlap^(1/4) */
  float corr;
  float overlap;                /* 0..1 */
} EtResult;

/* Ridge image of a raw frame. background may be NULL. Returns the ridge contrast. */
float et_enhance (const uint16_t *raw,
                  const uint16_t *background,
                  int8_t         *out);
EtProbe *et_probe_new (const int8_t *image);
void et_probe_free (EtProbe *probe);
EtResult et_probe_match (const EtProbe *probe,
                         const int8_t  *tmpl);
