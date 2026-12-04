#ifndef GRAND_HALL_H
#define GRAND_HALL_H

constant uint hallRows = 6;
constant float firstHallRow = 132.0;
constant float hallBay = 47.0;
constant float hallAisle = 23.5;
constant float3 torchColor = float3(1.0, 0.46, 0.16);

float3 hallCenterpieceOrigin(constant FrameUniforms &frame) {
    return float3(hallCenter(frame) + float2(0.0, hallFloor * hallScale.y - 0.04),
                  frame.hallStart + hallCenterpieceStation * hallScale.z);
}

float3 hallColumn(uint row, uint side, constant FrameUniforms &frame) {
    float sign = side == 0u ? -1.0 : 1.0;
    return float3(hallCenter(frame) + float2(sign * hallAisle * hallScale.x, 0.0),
                  frame.hallStart + (firstHallRow + float(row) * hallBay) * hallScale.z);
}

float3 hallTorch(float3 column, uint side) {
    return column + hallScale * float3(side == 0u ? 4.25 : -4.25, -5.5, -2.8);
}

float torchFlicker(uint lamp, constant FrameUniforms &frame) {
    float clock = tau * frame.hallTime / 128.0;
    float phase = tau * randomValue(frame.hallSeed + lamp * 317u);
    return 0.87 + 0.09 * sin(137.0 * clock + phase) + 0.06 * sin(251.0 * clock + 2.4 * phase)
        + 0.035 * sin(463.0 * clock + 4.1 * phase);
}

float3 hallLighting(float3 world, float3 normal, constant FrameUniforms &frame) {
    float row = (hallAlong(world.z, frame) - firstHallRow) / hallBay;
    int first = clamp(int(floor(row)), 0, int(hallRows) - 2);
    float3 light = float3(0.095, 0.112, 0.15) * (0.85 + 0.3 * saturate(normal.y));
    // The adjacent bays overlap in light, leaving the vault darker above the reach of the flames.
    for (int bay = first; bay <= first + 1; ++bay) {
        float blend = 1.0 - smoothstep(0.37, 1.0, abs(row - float(bay)));
        // Let the first and last torches light the portals, too.
        if ((bay == 0 && row < 0.0) || (bay == int(hallRows) - 1 && row > float(bay))) {
            blend = 1.0;
        }
        for (uint side = 0u; side < 2u; ++side) {
            float3 flame = hallTorch(hallColumn(uint(bay), side, frame), side) + float3(0.0, 2.0, 0.0);
            float3 ray = flame - world;
            float d2 = max(1.0, dot(ray, ray));
            float facing = 0.22 + 0.78 * saturate(dot(normal, ray) * rsqrt(d2));
            light += torchColor * (3.6 * blend * facing * torchFlicker(2u * uint(bay) + side, frame)
                                   / (1.0 + 0.0039 * d2));
        }
    }
    return light;
}

float3 hallStone(float3 world, float pixelWidth, constant FrameUniforms &frame) {
    float coarse = surfaceNoise(world, pixelWidth, 67u, 71u, frame);
    float detail = surfaceNoise(world, pixelWidth, 727u, 72u, frame);
    float mottling = mix(0.62, 1.22, 0.7 * coarse + 0.3 * detail);
    float weathering = surfaceNoise(world, pixelWidth, 29u, 73u, frame);
    float3 sandstone = mix(float3(0.22, 0.17, 0.12), float3(0.40, 0.32, 0.23), weathering);
    float3 limestone = mix(float3(0.21, 0.21, 0.20), float3(0.39, 0.37, 0.33), weathering);
    return mix(sandstone, limestone, randomValue(frame.hallSeed + 7u)) * mottling;
}

float3 hallWallLight(WallVertex in, float3 world, float3 dx, float3 dy, constant FrameUniforms &frame) {
    float3 geometric = cross(dx, dy);
    float lengthSquared = dot(geometric, geometric);
    float3 normal = lengthSquared > 1e-14 ? geometric * rsqrt(lengthSquared) : normalize(in.inward);
    normal *= dot(normal, in.toEye) < 0.0 ? -1.0 : 1.0;
    float footprint = max(length(dx), length(dy));
    float2 room = (in.worldXY - hallCenter(frame)) / hallScale.xy;
    float along = hallAlong(in.blockZ, frame);
    bool isFloor = normal.y > 0.88 && room.y < -15.0;
    bool vault = room.y > hallSpring - 0.6;
    float2 masonry = isFloor ? float2(room.x / 9.7, along / 12.4)
        : (vault ? float2(4.5 * atan2(room.x, max(0.6, room.y - hallSpring)), along / 8.1)
                 : float2(along / 9.8, room.y / 4.8));
    masonry.x += 0.5 * float(int(floor(masonry.y)) & 1);
    float2 cell = fract(masonry);
    float2 edge = min(cell, 1.0 - cell);
    float joint = smoothstep(0.012, 0.042 + 0.025 * footprint, min(edge.x, edge.y));
    float tile = randomValue(hash(uint(int(floor(masonry.x))) * 0x9e3779b9u
                    ^ uint(int(floor(masonry.y))) * 0x85ebca6bu ^ frame.hallSeed));

    float nearestBay = abs(fract((along - firstHallRow) / hallBay + 0.5) - 0.5) * hallBay;
    float rib = vault ? (1.0 - smoothstep(0.9, 2.5, nearestBay)) : 0.0;
    float molding = (!isFloor && !vault) ? 1.0 - smoothstep(0.4, 1.5, abs(room.y - 13.7)) : 0.0;
    float aisle = isFloor ? 1.0 - smoothstep(0.18, 0.75, abs(abs(room.x) - 10.0)) : 0.0;
    float3 albedo = hallStone(world, footprint, frame) * mix(0.81, 1.16, tile);
    albedo *= mix(0.48, 1.0, joint) * (1.0 + 0.38 * rib + 0.28 * molding);
    if (isFloor) {
        float2 fromBase = float2(abs(abs(room.x) - hallAisle), nearestBay);
        float contact = 1.0 - smoothstep(5.1, 10.4, max(fromBase.x, fromBase.y));
        albedo *= 1.0 - 0.48 * contact;
        float distance = length((world - hallCenterpieceOrigin(frame)).xz);
        float radius = frame.hallCenterpieceRadius;
        float shadow = 1.0 - smoothstep(0.73 * radius, radius + 3.5, distance);
        float border = 1.0 - smoothstep(0.24, 0.68, abs(distance - radius - 2.5));
        albedo = mix(albedo, float3(0.26, 0.18, 0.11), 0.70 * max(aisle, border));
        albedo *= 1.0 - 0.46 * shadow;
    }
    return albedo * hallLighting(world, normal, frame);
}

float3 hallAtmosphere(float3 color, float3 toEye, float depth, constant TunnelColors &colors) {
    float reach = 1.0 - smoothstep(198.0, 296.0, depth);
    return mix(colors.night * 0.6, color * colors.glow, exp(-0.0028 * length(toEye)) * reach);
}

struct HallVertex {
    float4 position [[position]];
    float3 world;
    float3 toEye;
    float level;
    float depth;
    uint piece [[flat]];
};

// Height and radius of the plinth, base moldings, fluted shaft, and stepped capital.
constant float2 pillars[] = {
    float2(-22.5, 6.1), float2(-21.4, 6.1), float2(-21.4, 5.25), float2(-19.6, 5.25),
    float2(-19.6, 4.5), float2(-17.8, 4.5), float2(-16.8, 3.5), float2(-14.8, 3.22),
    float2(27.8, 2.76), float2(29.1, 3.48), float2(31.0, 3.48), float2(32.4, 4.3),
    float2(33.4, 4.3), float2(33.4, 5.25), float2(35.0, 5.25), float2(43.3, 4.4)
};

constant float2 brackets[] = {
    float2(-2.8, 0.16), float2(-2.4, 0.36), float2(-0.9, 0.45), float2(-0.42, 0.78),
    float2(0.12, 1.02), float2(0.42, 1.02), float2(0.45, 0.22)
};

constant uint2 hallCorners[6] = {
    uint2(0, 0), uint2(1, 0), uint2(0, 1), uint2(0, 1), uint2(1, 0), uint2(1, 1)
};

constant float2 archMolding[] = {
    float2(2.45, -1.86), float2(0.68, -1.76), float2(0.0, -1.16),
    float2(0.0, 1.16), float2(0.68, 1.76), float2(2.45, 1.86)
};

vertex HallVertex hallStructureVertex(
    uint id [[vertex_id]], uint instance [[instance_id]], constant FrameUniforms &frame [[buffer(0)]],
    constant CameraState &camera [[buffer(2)]], constant uint &piece [[buffer(3)]]
) {
    uint2 corner = hallCorners[id % 6u];
    if (piece == 2u) {
        uint face = ((id / 6u) % 6u + corner.x) % 6u;
        float t = float(id / 36u + corner.y) / 24.0;
        float2 molding = archMolding[face];
        float x = mix(-hallAisle, hallAisle, t);
        float y = 32.0 + 8.3 * sin(0.5 * tau * t) + molding.x;
        float3 world = hallColumn(instance, 0u, frame) + hallScale * float3(x + hallAisle, y, molding.y);
        float4 position = project(world, camera.pose, frame.resolution.x / frame.resolution.y);
        return { position, world, camera.pose.origin - world, x, position.w, piece };
    }
    uint sides = piece != 0u ? 12u : 24u;
    uint row = id / (6u * sides) + corner.y;
    uint spoke = (id / 6u) % sides + corner.x;
    float angle = tau * float(spoke) / float(sides);
    float2 radial = junctionAxis(angle);
    float2 profile = piece != 0u ? brackets[row] : pillars[row];
    float3 origin = hallColumn(instance / 2u, instance % 2u, frame);
    if (piece != 0u) {
        origin = hallTorch(origin, instance % 2u);
        origin.x += hallScale.x * (instance % 2u == 0u ? 0.64 : -0.64) * min(0.0, profile.x);
        origin.z -= hallScale.z * 0.48 * min(0.0, profile.x);
    } else {
        float square = 1.0 / max(abs(radial.x), abs(radial.y));
        if (row <= 5u || row >= 12u) {
            profile.y *= square;
        } else {
            profile.y *= 1.0 + 0.055 * cos(8.0 * angle);
        }
        profile.y *= mix(0.89, 1.07, randomValue(frame.hallSeed + 31u));
    }
    float3 world = origin + hallScale * float3(radial.x * profile.y, profile.x, radial.y * profile.y);
    float4 position = project(world, camera.pose, frame.resolution.x / frame.resolution.y);
    return { position, world, camera.pose.origin - world, profile.x, position.w, piece };
}

fragment float4 hallStructureFragment(
    HallVertex in [[stage_in]], constant FrameUniforms &frame [[buffer(0)]], constant TunnelColors &colors [[buffer(1)]]
) {
    float3 dx = dfdx(in.world);
    float3 dy = dfdy(in.world);
    float3 normal = normalize(cross(dx, dy));
    normal *= dot(normal, in.toEye) < 0.0 ? -1.0 : 1.0;
    float footprint = max(length(dx), length(dy));
    float3 material = hallStone(in.world, footprint, frame);
    if (in.piece == 1u) {
        float hotRim = smoothstep(-0.35, 0.4, in.level);
        material = mix(float3(0.036, 0.029, 0.024), float3(0.22, 0.12, 0.058), hotRim);
        float glint = pow(saturate(dot(normal, normalize(in.toEye))), 12.0);
        material += float3(0.15, 0.075, 0.03) * glint;
    } else {
        float section = in.piece == 0u ? 6.5 : 4.2;
        float joints = abs(fract((in.level + 16.8) / section + 0.5) - 0.5) * section;
        float seam = smoothstep(0.035, 0.16 + 0.25 * footprint, joints);
        material *= mix(0.65, 1.10, seam);
    }
    float3 light = material * hallLighting(in.world, normal, frame);
    float3 color = hallAtmosphere(light, in.toEye, in.depth, colors);
    return float4(color / (1.0 + 0.42 * color), 1.0);
}

struct FlameVertex {
    float4 position [[position]];
    float2 uv;
    float depth;
    uint lamp [[flat]];
};

vertex FlameVertex hallFlameVertex(
    uint id [[vertex_id]], uint instance [[instance_id]], constant FrameUniforms &frame [[buffer(0)]],
    constant CameraState &camera [[buffer(2)]]
) {
    float3 torch = hallTorch(hallColumn(instance / 2u, instance % 2u, frame), instance % 2u);
    float3 toEye = camera.pose.origin - torch;
    float2 horizontal = float2(toEye.z, -toEye.x);
    horizontal *= rsqrt(max(0.001, dot(horizontal, horizontal)));
    float2 uv = float2(hallCorners[id]) * 2.0 - 1.0;
    float3 world = torch + hallScale.xyx * float3(horizontal.x * uv.x * 5.9, 2.1 + 4.4 * uv.y, horizontal.y * uv.x * 5.9);
    float4 position = project(world, camera.pose, frame.resolution.x / frame.resolution.y);
    return { position, uv, position.w, instance };
}

fragment float4 hallFlameFragment(FlameVertex in [[stage_in]], constant FrameUniforms &frame [[buffer(0)]]) {
    float phase = tau * randomValue(frame.hallSeed + in.lamp * 317u);
    float clock = tau * frame.hallTime / 128.0;
    float height = (2.1 + 4.4 * in.uv.y) / (3.5 + 0.60 * sin(171.0 * clock + phase));
    float rise = saturate(height);
    float width = mix(0.23, 0.035, pow(rise, 1.18));
    float sway = 0.13 * rise * sin(259.0 * clock + phase - 5.0 * rise);
    float tongue = 0.034 * sin(481.0 * clock + 12.0 * rise + phase);
    float sideways = abs(in.uv.x - sway - tongue * rise);
    float silhouette = (1.0 - smoothstep(0.38 * width, width, sideways))
        * smoothstep(-0.045, 0.14, height) * (1.0 - smoothstep(0.78, 1.06, height));
    float core = (1.0 - smoothstep(0.17 * width, 0.60 * width, sideways))
        * smoothstep(0.03, 0.19, height) * (1.0 - smoothstep(0.43, 0.83, height));
    float halo = exp(-5.8 * in.uv.x * in.uv.x - 6.6 * (in.uv.y + 0.12) * (in.uv.y + 0.12));
    halo *= 1.0 - smoothstep(0.75, 1.0, max(abs(in.uv.x), abs(in.uv.y)));
    float3 light = float3(0.20, 0.054, 0.008) * halo
        + float3(0.95, 0.31, 0.055) * silhouette + float3(0.67, 0.55, 0.26) * core;
    float reach = 1.0 - smoothstep(198.0, 296.0, in.depth);
    return float4(light * torchFlicker(in.lamp, frame) * reach, 0.0);
}

struct HallMeshVertex {
    float3 position;
    float3 normal;
    uint material;
};

struct FurnishingVertex {
    float4 position [[position]];
    float3 world;
    float3 local;
    float3 normal;
    float3 toEye;
    float depth;
    uint material [[flat]];
};

float3 rotateFurnishing(float3 point, float turn) {
    float c = cos(turn);
    float s = sin(turn);
    return float3(c * point.x + s * point.z, point.y, c * point.z - s * point.x);
}

vertex FurnishingVertex hallFurnishingVertex(
    uint id [[vertex_id]], constant FrameUniforms &frame [[buffer(0)]],
    constant CameraState &camera [[buffer(2)]], const device HallMeshVertex *mesh [[buffer(4)]]
) {
    float turn = -hallAisleSide(frame) * mix(0.21, 0.52, randomValue(frame.hallSeed + 83u));
    HallMeshVertex sample = mesh[id];
    float3 world = hallCenterpieceOrigin(frame) + rotateFurnishing(sample.position, turn);
    float4 position = project(world, camera.pose, frame.resolution.x / frame.resolution.y);
    return { position, world, sample.position, rotateFurnishing(sample.normal, turn),
             camera.pose.origin - world, position.w, sample.material };
}

fragment float4 hallFurnishingFragment(
    FurnishingVertex in [[stage_in]], constant FrameUniforms &frame [[buffer(0)]],
    constant TunnelColors &colors [[buffer(1)]]
) {
    float3 normal = normalize(in.normal);
    float3 eye = normalize(in.toEye);
    normal *= dot(normal, eye) < 0.0 ? -1.0 : 1.0;
    float footprint = max(length(dfdx(in.world)), length(dfdy(in.world)));
    float detail = surfaceNoise(in.world, footprint, 605u, 81u, frame);
    float3 albedo;
    float shine = 0.0;
    float3 emission(0.0);
    float clock = tau * frame.hallTime / 128.0;
    switch (in.material) {
    case 0u:
        albedo = 1.25 * hallStone(in.world, footprint, frame);
        break;
    case 1u:
        albedo = float3(0.17, 0.17, 0.19) * (0.71 + 0.65 * detail);
        shine = 0.13;
        break;
    case 2u: {
        float2 grid = 2.4 * float2(in.local.x + 0.42 * in.local.y, in.local.z + 0.7 * in.local.y);
        uint2 cell = uint2(int2(floor(grid)));
        uint key = cell.x * 0x9e3779b9u ^ cell.y * 0x85ebca6bu;
        float2 offset = 0.32 * (float2(randomValue(key), randomValue(key + 1u)) - 0.5);
        float dist = length((fract(grid) - 0.5 - offset) * float2(1.0, 1.16));
        float radius = mix(0.22, 0.48, randomValue(key + 2u));
        float edge = 1.0 - smoothstep(radius - 0.095, radius + 0.035, dist);
        float grain = mix(edge * mix(0.36, 1.0, randomValue(key + 3u)), 0.55, smoothstep(0.14, 0.48, footprint));
        albedo = mix(float3(0.28, 0.115, 0.026), float3(0.94, 0.65, 0.19), grain);
        shine = 0.35 + 0.40 * grain;
        break;
    }
    case 3u:
        albedo = float3(0.72, 0.39, 0.105) * (0.67 + 0.55 * detail);
        shine = 0.69;
        break;
    case 4u:
        albedo = mix(float3(0.17, 0.095, 0.055), float3(0.12, 0.31, 0.25), smoothstep(0.33, 0.65, detail));
        shine = 0.44;
        break;
    case 5u: {
        float spread = length(in.local.xz);
        float wave = 3.9 * spread - 97.0 * clock;
        float waves = sin(wave) + 0.30 * sin(2.2 * in.local.x + 109.0 * clock);
        normal = normalize(normal + float3(cos(wave), 0.0, sin(wave)) * 0.10);
        albedo = mix(float3(0.033, 0.13, 0.17), float3(0.10, 0.29, 0.33), saturate(0.5 + 0.35 * waves));
        emission = float3(0.015, 0.040, 0.065) * (0.67 + 0.33 * waves);
        shine = 0.61;
        break;
    }
    case 6u: {
        float flow = 0.5 + 0.5 * sin(11.0 * in.local.y - 181.0 * clock + 5.0 * length(in.local.xz));
        albedo = float3(0.20, 0.44, 0.53) * (0.62 + 0.46 * flow);
        emission = float3(0.13, 0.24, 0.32) * (0.50 + 0.65 * flow);
        shine = 0.45;
        break;
    }
    case 7u:
        albedo = float3(0.94, 0.63, 0.17) * (0.77 + 0.29 * detail);
        shine = 1.13;
        break;
    case 8u:
        albedo = float3(0.60, 0.64, 0.72) * (0.78 + 0.25 * detail);
        shine = 1.08;
        break;
    case 9u:
    case 10u:
    case 11u: {
        float3 tint = in.material == 9u ? float3(0.69, 0.023, 0.065)
                   : (in.material == 10u ? float3(0.025, 0.58, 0.22) : float3(0.065, 0.18, 0.79));
        float facet = saturate(dot(normal, normalize(float3(-0.37, 0.78, -0.53))));
        albedo = tint * mix(0.23, 1.26, facet);
        emission = tint * 0.10 * facet;
        shine = 1.19;
        break;
    }
    case 12u: {
        float grain = sin(17.0 * in.local.y + 8.0 * in.local.z + 4.1 * detail);
        float joint = smoothstep(0.018, 0.07, abs(fract(0.89 * in.local.y + 0.5) - 0.5));
        albedo = float3(0.29, 0.104, 0.031) * mix(0.45, 1.15, joint) * (0.94 + 0.17 * grain);
        shine = 0.12;
        break;
    }
    case 13u: {
        // Sample in sculpted coordinates so the veins run continuously through the marble.
        float3 p = in.local;
        uint seed = frame.hallSeed ^ 0xd8346e7bu;
        float clouds = noise(p * 0.14, 0u, seed);
        float variation = noise(p * 0.39, 0u, seed + 17u);
        float layer = dot(p, float3(0.104, 0.059, 0.117)) + 0.88 * clouds + 0.24 * variation;
        float distance = abs(fract(layer) - 0.5);
        float width = clamp(0.16 * footprint, 0.008, 0.065);
        float veining = 1.0 - smoothstep(0.015, 0.038 + width, distance);
        float edge = 1.0 - smoothstep(0.035, 0.14 + width, distance);
        float3 marble = mix(float3(0.56, 0.60, 0.62), float3(0.92, 0.91, 0.86),
                           saturate(0.37 + 0.72 * clouds - 0.34 * edge));
        albedo = mix(marble, float3(0.27, 0.33, 0.40), veining * (0.51 + 0.29 * variation));
        shine = 0.26;
        break;
    }
    default:
        albedo = float3(0.55, 0.043, 0.025) * (0.8 + 0.46 * detail);
        shine = 0.18;
        break;
    }
    float3 light = hallLighting(in.world, normal, frame);
    float3 facing = normalize(eye + normalize(in.toEye + float3(0.0, 12.0, 6.0)));
    float gloss = pow(saturate(dot(normal, facing)), 19.0);
    float3 color = hallAtmosphere(albedo * light + shine * gloss * (light + 0.12) + emission,
                                  in.toEye, in.depth, colors);
    return float4(color / (1.0 + 0.42 * color), 1.0);
}

#endif
