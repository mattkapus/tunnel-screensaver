#include <metal_stdlib>
using namespace metal;

constant float tau = 6.28318530718;
constant uint blockLength = 512;
constant float nearPlane = 0.18;
constant float farPlane = 300.0;
constant float wallRadius = 17.8;
constant float junctionSpacing = 128.0;
constant uint ringsPerJunction = 96;
constant uint ringsPerArm = 32;
constant float armReach = 320.0;
constant float3 hallScale = float3(1.36, 1.32, 1.50);
constant float hallLength = 512.0 * hallScale.z;
constant float hallCenterpieceStation = 254.0;

enum class WallMaterial : uint {
    light, dirt, stone, dirtAndStone
};

struct FrameUniforms {
    float2 resolution;
    float blockOffset;
    uint block;
    uint2 seed;
    uint spokesPerRing;
    uint specksPerCell;
    float turnLoad;
    float cameraMotion;
    float cameraElapsed;
    float wallTransparency;
    WallMaterial wallMaterial;
    float rootAmount;
    float goldAmount;
    float silverAmount;
    float4 pastBranchFrequencies;
    float4 branchFrequencies;
    float gemstoneAmount;
    float hallStart;
    uint hallSeed;
    float hallTime;
    uint hallEarly;
    float hallCenterpieceRadius;
};

bool showsRoots(constant FrameUniforms &frame) {
    return frame.rootAmount > 0.0 && (frame.wallMaterial == WallMaterial::dirt
        || frame.wallMaterial == WallMaterial::dirtAndStone);
}

bool hasSolidDetails(constant FrameUniforms &frame) {
    float along = frame.blockOffset - frame.hallStart;
    return showsRoots(frame) || (frame.hallSeed != 0u && along >= -310.0 && along < 530.0 * hallScale.z);
}

struct TunnelTone {
    float3 haze;
    float3 light;
    float3 highlight;
    float3 speck;
};

struct TunnelColors {
    TunnelTone first;
    TunnelTone second;
    float3 night;
    float glow;
    TunnelTone rockFirst;
    TunnelTone rockSecond;
};

struct TunnelFrame {
    float3 origin;
    float3 right;
    float3 up;
    float3 forward;
};

struct CameraState {
    TunnelFrame pose;
    float4 motion;
    float4 velocity;
};

struct WallVertex {
    float4 position [[position]];
    float2 materialRadial;
    float blockZ;
    float depth;
    float3 toEye;
    float3 inward;
    float3 around;
    float elevation;
    float junctionCrease;
    float armFade;
    float stoneCover;
    float2 worldXY;
    float hall;
};

struct ParticleVertex {
    float4 position [[position]];
    float2 uv;
    float3 color;
    float intensity;
};

float phase(float z, float wavelength) {
    // These waves use wavelengths that divide a block, so their phase is continuous across blocks.
    return fract(z / wavelength) * tau;
}

uint hash(uint n) {
    n = (n ^ (n >> 16)) * 0x7feb352du;
    n = (n ^ (n >> 15)) * 0x846ca68bu;
    return n ^ (n >> 16);
}

float randomValue(uint seed) {
    return float(hash(seed) & 0xffffffu) / 16777216.0;
}

uint channelSeed(constant FrameUniforms &frame, uint channel) {
    return hash(frame.seed.x ^ channel) ^ (frame.seed.y + channel);
}

float lattice(int3 p, uint firstCell, uint seed) {
    return randomValue(seed ^ (uint(p.x) * 0x9e3779b9u)
        ^ (uint(p.y) * 0x85ebca6bu) ^ ((firstCell + uint(p.z)) * 0xc2b2ae35u));
}

// The block and the local cell index identify the same lattice points on both sides of a block boundary.
float noise(float3 p, uint firstCell, uint seed) {
    int3 cell = int3(floor(p));
    float3 f = fract(p);
    float3 w = f * f * (3.0 - 2.0 * f);
    float a = mix(lattice(cell, firstCell, seed), lattice(cell + int3(1, 0, 0), firstCell, seed), w.x);
    float b = mix(lattice(cell + int3(0, 1, 0), firstCell, seed), lattice(cell + int3(1, 1, 0), firstCell, seed), w.x);
    float c = mix(lattice(cell + int3(0, 0, 1), firstCell, seed), lattice(cell + int3(1, 0, 1), firstCell, seed), w.x);
    float d = mix(lattice(cell + int3(0, 1, 1), firstCell, seed), lattice(cell + int3(1, 1, 1), firstCell, seed), w.x);
    return mix(mix(a, b, w.y), mix(c, d, w.y), w.z);
}

float axialNoise(float z, uint spacing, uint channel, constant FrameUniforms &frame) {
    float position = z / float(spacing);
    uint cell = frame.block * (blockLength / spacing) + uint(int(floor(position)));
    uint seed = channelSeed(frame, channel);
    float t = fract(position);
    // Quintic interpolation keeps both the direction and curvature smooth at each knot.
    float weight = t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
    float a = randomValue(cell ^ seed);
    float b = randomValue((cell + 1u) ^ seed);
    return 2.0 * mix(a, b, weight) - 1.0;
}

float3 centerline(float z, constant FrameUniforms &frame) {
    return float3(
        31.0 * axialNoise(z, 128, 1, frame) + 4.0 * axialNoise(z + 24.0, 64, 2, frame),
        22.0 * axialNoise(z + 48.0, 128, 3, frame) + 3.0 * axialNoise(z + 8.0, 64, 4, frame),
        z
    );
}

float easeQuintic(float start, float end, float x) {
    float t = saturate((x - start) / (end - start));
    return t * t * t * (t * (6.0 * t - 15.0) + 10.0);
}

float hallAlong(float z, constant FrameUniforms &frame) {
    return (z - frame.hallStart) / hallScale.z;
}

float hallEnvelope(float z, constant FrameUniforms &frame) {
    if (frame.hallSeed == 0u) {
        return 0.0;
    }
    float along = hallAlong(z, frame);
    return easeQuintic(38.0, 112.0, along) * (1.0 - easeQuintic(400.0, 474.0, along));
}

float2 hallCenter(constant FrameUniforms &frame) {
    return float2(18.0, 10.0) * (float2(randomValue(frame.hallSeed), randomValue(frame.hallSeed + 1u)) - 0.5);
}

float hallAisleSide(constant FrameUniforms &frame) {
    return (frame.hallSeed & 2u) != 0u ? 1.0 : -1.0;
}

constant float hallHalfWidth = 55.0;
constant float hallFloor = -22.0;
constant float hallSpring = 16.0;
constant float hallVault = 27.0;

float2 hallCrossSection(float2 radial) {
    float side = hallHalfWidth / max(0.001, abs(radial.x));
    if (radial.y < 0.0) {
        return hallScale.xy * radial * min(side, hallFloor / radial.y);
    }
    // Intersect the ray with the upper half of the barrel vault.
    float2 ray = radial / float2(hallHalfWidth, hallVault);
    float center = hallSpring / hallVault;
    float a = dot(ray, ray);
    float b = ray.y * center;
    float vault = (b + sqrt(b * b + a * (1.0 - center * center))) / a;
    return hallScale.xy * radial * (vault * radial.y >= hallSpring ? min(side, vault) : side);
}

TunnelFrame makeFrame(float3 origin, float3 direction, float bank) {
    float3 forward = normalize(direction);
    float3 levelRight = normalize(cross(float3(0.0, 1.0, 0.0), forward));
    float3 levelUp = cross(forward, levelRight);
    float3 right = cos(bank) * levelRight + sin(bank) * levelUp;
    return { origin, right, cross(forward, right), forward };
}

enum class JunctionKind : uint {
    none, fork, merge, loop
};

struct JunctionPlan {
    float angle;
    float start;
    float end;
    float spread;
    float branchScale;
    uint route;
    JunctionKind kind;
};

struct Junction {
    float angle;
    float separation;
    float branchScale;
    uint route;
    JunctionKind kind;
};

JunctionPlan planJunction(int cell, constant FrameUniforms &frame) {
    int rel = cell - int(floor(frame.blockOffset / junctionSpacing));
    float frequency = rel < 0 ? frame.pastBranchFrequencies[clamp(rel + 4, 0, 3)]
                              : frame.branchFrequencies[min(rel, 3)];
    uint worldCell = frame.block * 4u + uint(cell);
    uint seed = hash((worldCell * 0x9e3779b9u) ^ channelSeed(frame, 51));
    float type = randomValue(seed + 7u);
    JunctionKind kind = randomValue(seed) >= mix(0.045, 1.0, frequency) ? JunctionKind::none
        : (type < 0.48 ? JunctionKind::fork : (type < 0.90 ? JunctionKind::merge : JunctionKind::loop));
    float hallCell = float(cell) * junctionSpacing - frame.hallStart;
    // Reserve the approach and exit for the hall, including the reach of independent branches.
    float approach = frame.hallEarly != 0u ? -128.0 : -384.0;
    if (frame.hallSeed != 0u && hallCell >= approach && hallCell < hallLength + 384.0) {
        kind = JunctionKind::none;
    }
    uint route = uint(randomValue(seed + 6u) >= 0.5);
    // Spread neighboring junctions around the passage so their independent arms have room.
    uint turn = worldCell * 0x61c88647u + channelSeed(frame, 52);
    float angle = (float(turn >> 8) / 16777216.0 - 0.5) * tau + 0.22 * (randomValue(seed + 1u) - 0.5);
    if (kind == JunctionKind::fork && route == 1u) {
        angle += 0.5 * tau;
    }
    angle = atan2(sin(angle), cos(angle));
    return {
        angle,
        mix(9.0, 17.0, randomValue(seed + 2u)),
        kind == JunctionKind::loop ? mix(112.0, 120.0, randomValue(seed + 3u))
                                   : mix(82.0, 108.0, randomValue(seed + 3u)),
        mix(49.0, 64.0, randomValue(seed + 4u)),
        mix(0.82, 0.95, randomValue(seed + 5u)),
        route, kind
    };
}

float2 junctionAxis(float angle) {
    return float2(cos(angle), sin(angle));
}

float2 forkExit(JunctionPlan plan) {
    return plan.kind == JunctionKind::fork ? -0.38 * plan.spread * junctionAxis(plan.angle) : float2(0.0);
}

float3 routeBackbone(float z, constant FrameUniforms &frame) {
    int cell = int(floor(z / junctionSpacing));
    float local = z - float(cell) * junctionSpacing;
    JunctionPlan plan = planJunction(cell, frame);
    float t = plan.kind == JunctionKind::fork ? saturate((local - plan.start) / (plan.end - plan.start))
                                              : local / junctionSpacing;
    float ease = t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
    // The choice of an outgoing leg changes the anchor of the next stretch of the flight.
    float2 offset = mix(forkExit(planJunction(cell - 1, frame)), forkExit(plan), ease);
    float3 origin = centerline(z, frame) + float3(offset, 0.0);
    if (frame.hallSeed != 0u) {
        float along = hallAlong(z, frame);
        float centered = easeQuintic(4.0, 108.0, along) * (1.0 - easeQuintic(404.0, 508.0, along));
        origin.xy = mix(origin.xy, hallCenter(frame), centered);
    }
    return origin;
}

TunnelFrame tunnelFrame(float z, constant FrameUniforms &frame) {
    // Shared cross-section planes keep the walls from folding over at the junction.
    return { routeBackbone(z, frame), float3(1.0, 0.0, 0.0),
             float3(0.0, 1.0, 0.0), float3(0.0, 0.0, 1.0) };
}

Junction junctionProfile(JunctionPlan plan, float local) {
    float along = plan.kind == JunctionKind::merge ? junctionSpacing - local : local;
    float t = saturate((along - plan.start) / (plan.end - plan.start));
    float separation = 0.0;
    if (plan.kind == JunctionKind::loop) {
        float swell = 4.0 * t * (1.0 - t);
        separation = plan.spread * swell * swell;
    } else if (plan.kind != JunctionKind::none) {
        separation = plan.spread * (0.5 - 0.5 * cos(0.5 * tau * t));
        float tail = max(0.0, along - plan.end);
        // Separate arms keep going away from their junction as their own passage.
        separation += (0.89 + 0.22 * cos(plan.angle)) * (tail - 26.0 * (1.0 - exp(-tail / 26.0)));
    }
    uint route = plan.kind == JunctionKind::loop ? plan.route : 0u;
    return { plan.angle, separation, plan.branchScale, route, plan.kind };
}

Junction junctionAt(float z, constant FrameUniforms &frame) {
    int cell = int(floor(z / junctionSpacing));
    return junctionProfile(planJunction(cell, frame), z - float(cell) * junctionSpacing);
}

float2 laneOffset(Junction junction, uint lane) {
    float fraction = junction.kind == JunctionKind::loop ? (lane == 0u ? -0.30 : 0.70) : float(lane);
    return junctionAxis(junction.angle) * junction.separation * fraction;
}

float3 inTunnelPlane(TunnelFrame tunnel, float2 offset) {
    return tunnel.origin + tunnel.right * offset.x + tunnel.up * offset.y;
}

float3 flightCenter(float z, constant FrameUniforms &frame) {
    Junction junction = junctionAt(z, frame);
    float3 center = routeBackbone(z, frame) + float3(laneOffset(junction, junction.route), 0.0);
    if (frame.hallSeed != 0u) {
        float along = hallAlong(z, frame);
        // Approach between the pillars, then move into the side aisle before reaching the centerpiece.
        float aisle = easeQuintic(207.0, 260.0, along) * (1.0 - easeQuintic(317.0, 373.0, along));
        center.x += hallAisleSide(frame) * 33.0 * hallScale.x * aisle;
        center.y += hallScale.y * 1.9 * aisle;
    }
    return center;
}

kernel void updateCamera(constant FrameUniforms &frame [[buffer(0)]], device CameraState &camera [[buffer(1)]]) {
    float z = frame.blockOffset;
    float sampleStep = 11.0 + 2.0 * sqrt(frame.turnLoad);
    float3 behind = flightCenter(z - sampleStep, frame);
    float3 center = flightCenter(z, frame);
    float3 ahead = flightCenter(z + sampleStep, frame);
    float3 fartherAhead = flightCenter(z + 2.0 * sampleStep, frame);

    float3 tangent = normalize(ahead - behind);
    float3 curvature = ((ahead - center) - (center - behind)) / (sampleStep * sampleStep);
    float3 lateral = curvature - tangent * dot(curvature, tangent);

    // Compress the squared-speed load for the camera so fast turn reversals stay smooth.
    float responseLoad = frame.turnLoad / (0.7 + 0.3 * frame.turnLoad);

    // Drift to the outside of the bend. The soft limit keeps the eye clear of the wall.
    float3 outward = -22.0 * responseLoad * lateral;
    float3 drift = 3.2 * outward * rsqrt(1.0 + dot(outward, outward));
    TunnelFrame level = makeFrame(center, fartherAhead - center, 0.0);

    // Anticipate the next part of the turn. A right bend lowers the camera's right side.
    float3 nextCurvature = ((fartherAhead - ahead) - (ahead - center)) / (sampleStep * sampleStep);
    float lean = dot(mix(curvature, nextCurvature, 0.55), level.right) * (38.0 * responseLoad);
    float bank = -0.47 * lean * rsqrt(1.0 + lean * lean);
    float4 target = float4(drift, bank) * frame.cameraMotion;

    if (frame.cameraElapsed < 0.0) {
        camera.motion = target;
        camera.velocity = float4(0.0);
    } else {
        // A critically damped spring carries motion through turn reversals.
        // Roll catches up sooner than sideways drift.
        float dt = frame.cameraElapsed;
        float4 frequency = float4(4.8, 4.8, 4.8, 6.3);
        float4 error = camera.motion - target;
        float4 rate = camera.velocity + frequency * error;
        float4 decay = exp(-frequency * dt);
        camera.motion = target + (error + rate * dt) * decay;
        camera.velocity = (camera.velocity - frequency * rate * dt) * decay;
    }

    float3 eye = center + camera.motion.xyz;
    // At cruise speed aim as before. At high speed, blend in more of the committed
    // route ahead so the camera starts turning sooner and spreads the turn out.
    float anticipation = smoothstep(1.0, 5.0, sqrt(frame.turnLoad));
    float3 focus = fartherAhead;
    if (anticipation > 0.0) {
        float lookAhead = z + 2.0 * sampleStep;
        float3 nearGuide = flightCenter(lookAhead + 12.0 * anticipation, frame);
        float3 farGuide = flightCenter(lookAhead + 24.0 * anticipation, frame);
        focus = 0.48 * focus + 0.34 * nearGuide + 0.18 * farGuide;
    }
    // Frame the centerpiece on approach, then ease the view forward before flying past it.
    float hall = hallEnvelope(z, frame);
    if (hall > 0.0) {
        float along = hallAlong(z, frame);
        float depth = focus.z - z;
        float toCenterpiece = (hallCenterpieceStation - along) * hallScale.z;
        float2 displayCenter = hallCenter(frame) + float2(0.0, hallFloor * hallScale.y + 13.0);
        float2 look = eye.xy + (displayCenter - eye.xy) * (depth / max(36.0, toCenterpiece));
        float glance = easeQuintic(81.0, 121.0, along) * (1.0 - easeQuintic(232.0, 267.0, along));
        focus.xy = mix(focus.xy + float2(0.0, 2.9 * hall), look, 0.84 * glance);
    }
    camera.pose = makeFrame(eye, focus - eye, camera.motion.w);
}

float4 project(float3 point, TunnelFrame camera, float aspect) {
    float3 ray = point - camera.origin;
    float z = dot(ray, camera.forward);
    float lens = 1.46;
    return float4(
        dot(ray, camera.right) * lens / aspect,
        dot(ray, camera.up) * lens,
        (z - nearPlane) * (farPlane / (farPlane - nearPlane)),
        z
    );
}

float ringRadius(float z, constant FrameUniforms &frame) {
    return wallRadius
        + 2.6 * axialNoise(z, 128, 7, frame)
        + 1.4 * axialNoise(z + 12.0, 32, 8, frame);
}

float passageRadius(float z, float local, JunctionPlan plan, constant FrameUniforms &frame) {
    // Use one radius inside the junction so its contact points can be placed exactly.
    float along = plan.kind == JunctionKind::merge ? junctionSpacing - local : local;
    float join = smoothstep(0.0, plan.start, along) * (1.0 - smoothstep(plan.end, junctionSpacing, along));
    if (plan.kind == JunctionKind::none) {
        return ringRadius(z, frame);
    }
    return mix(ringRadius(z, frame), ringRadius(z - local + junctionSpacing * 0.5, frame), join);
}

float passageRadius(float z, constant FrameUniforms &frame) {
    int cell = int(floor(z / junctionSpacing));
    return passageRadius(z, z - float(cell) * junctionSpacing, planJunction(cell, frame), frame);
}

constant uint geologySpacing = 128;
constant float geologyShares[] = { 0.0, 0.32, 0.5, 0.68, 1.0 };

float sectionStoneShare(uint cell, uint seed) {
    uint type = uint(5.0 * randomValue((cell * 0x9e3779b9u) ^ seed));
    return geologyShares[type];
}

float geologyTransition(float position, uint boundary, uint seed) {
    uint key = (boundary * 0x85ebca6bu) ^ seed;
    float contact = mix(-30.0, 30.0, randomValue(key));
    float width = mix(14.0, 20.0, randomValue(key ^ 0xc2b2ae35u));
    return smoothstep(contact - width, contact + width, position);
}

float stoneShare(float z, constant FrameUniforms &frame) {
    float spacing = float(geologySpacing);
    int cell = int(floor(z / spacing));
    float local = z - float(cell) * spacing;
    uint worldCell = frame.block * (blockLength / geologySpacing) + uint(cell);
    uint boundarySeed = channelSeed(frame, 63);
    uint materialSeed = channelSeed(frame, 60);
    // Neighboring sections sample the same contact. The contacts leave room for stretches of pure material.
    float left = geologyTransition(local, worldCell, boundarySeed);
    float right = geologyTransition(local - spacing, worldCell + 1u, boundarySeed);
    float share = mix(sectionStoneShare(worldCell - 1u, materialSeed), sectionStoneShare(worldCell, materialSeed), left);
    return mix(share, sectionStoneShare(worldCell + 1u, materialSeed), right);
}

float wallStoneCover(float z, float2 radial, constant FrameUniforms &frame) {
    if (frame.wallMaterial != WallMaterial::dirtAndStone) {
        return frame.wallMaterial == WallMaterial::stone ? 1.0 : 0.0;
    }
    float share = stoneShare(z, frame);
    if (share <= 0.0 || share >= 1.0) {
        return share;
    }
    // Break up the contact around the circumference. Circular coordinates keep the patches seamless.
    float coarse = noise(float3(radial * 2.6, z / 32.0), frame.block * 16u, channelSeed(frame, 61));
    float detail = noise(float3(radial * 5.4, z / 16.0), frame.block * 32u, channelSeed(frame, 62));
    float patch = 0.5 + 1.55 * (mix(coarse, detail, 0.27) - 0.5);
    float contact = mix(1.36, -0.36, share);
    return smoothstep(contact - 0.055, contact + 0.055, patch);
}

float wallRelief(float z, float angle, float2 radial, float stone, constant FrameUniforms &frame) {
    float relief = sin(3.0 * angle + 2.8 * axialNoise(z, 64, 9, frame))
        + 0.65 * cos(5.0 * angle + 3.1 * axialNoise(z + 16.0, 32, 10, frame));
    if (stone > 0.0) {
        float ledges = noise(float3(radial * 4.2, z / 8.0), frame.block * 64u, channelSeed(frame, 27));
        float chips = noise(float3(radial * 8.1, z / 4.0), frame.block * 128u, channelSeed(frame, 28));
        relief += stone * (2.8 * (ledges - 0.5) + 0.85 * (abs(2.0 * chips - 1.0) - 0.3));
    }
    return relief;
}

float junctionContact(JunctionPlan plan, float distance) {
    float ratio = saturate(distance / plan.spread);
    // Invert the separation profile to put a mesh ring at the exact point of contact.
    float t = plan.kind == JunctionKind::loop
        ? 0.5 * (1.0 - sqrt(1.0 - sqrt(ratio)))
        : acos(1.0 - 2.0 * ratio) / (0.5 * tau);
    return mix(plan.start, plan.end, t);
}

float contactSpacing(float t) {
    return 0.5 - 0.5 * cos(0.5 * tau * t);
}

struct JunctionRing {
    float local;
    float rotation;
    uint contact; // 0 for a normal ring, 1 for inner tangency, 2 for outer tangency.
};

JunctionRing sampleJunction(JunctionPlan plan, float radius, uint row) {
    if (plan.kind == JunctionKind::none) {
        return { float(row) * (junctionSpacing / float(ringsPerJunction)), 0.0, 0u };
    }

    uint step = plan.kind == JunctionKind::merge ? ringsPerJunction - row : row;
    bool loop = plan.kind == JunctionKind::loop;
    float inner = junctionContact(plan, radius * (1.0 - plan.branchScale));
    float outer = junctionContact(plan, radius * (1.0 + plan.branchScale));
    float endInner = plan.start + plan.end - inner;
    float endOuter = plan.start + plan.end - outer;
    float along;
    uint contact = 0u;
    if (step < 12u) {
        along = mix(0.0, inner, float(step) / 12.0);
    } else if (step < 32u) {
        along = mix(inner, outer, contactSpacing(float(step - 12u) / 20.0));
        contact = step == 12u ? 1u : 0u;
    } else if (!loop) {
        along = mix(outer, junctionSpacing, float(step - 32u) / 64.0);
        contact = step == 32u ? 2u : 0u;
    } else if (step < 64u) {
        along = mix(outer, endOuter, float(step - 32u) / 32.0);
        contact = step == 32u ? 2u : 0u;
    } else if (step < 84u) {
        along = mix(endOuter, endInner, contactSpacing(float(step - 64u) / 20.0));
        contact = step == 64u ? 2u : 0u;
    } else {
        along = mix(endInner, junctionSpacing, float(step - 84u) / 12.0);
        contact = step == 84u ? 1u : 0u;
    }
    float release = loop ? endInner : outer;
    float rotation = smoothstep(0.0, inner, along) * (1.0 - smoothstep(release, junctionSpacing, along));
    float local = plan.kind == JunctionKind::merge ? junctionSpacing - along : along;
    return { local, rotation, contact };
}

JunctionRing wallRing(JunctionPlan plan, float midRadius, uint row, bool side, float outgoingReach) {
    if (side && plan.kind == JunctionKind::merge) {
        if (row < ringsPerArm) {
            float t = float(row) / float(ringsPerArm);
            return { -armReach * (1.0 - t) * (1.0 - t), 0.0, 0u };
        }
        row -= ringsPerArm;
    } else if (side && plan.kind == JunctionKind::fork && row > ringsPerJunction) {
        float t = float(row - ringsPerJunction) / float(ringsPerArm);
        return { junctionSpacing + outgoingReach * t * t, 0.0, 0u };
    }
    return sampleJunction(plan, midRadius, min(row, ringsPerJunction));
}

float3 armOrigin(float z, float local, JunctionPlan plan, constant FrameUniforms &frame) {
    if (local >= 0.0 && local <= junctionSpacing) {
        return routeBackbone(z, frame);
    }

    // Beyond their attachment cell, the independent arms have their own centerlines.
    float anchorZ = z - local + (local < 0.0 ? 0.0 : junctionSpacing);
    float3 anchor = routeBackbone(anchorZ, frame);
    float travel = z - anchorZ;
    float2 tangent = 0.5 * (centerline(anchorZ + 1.0, frame).xy - centerline(anchorZ - 1.0, frame).xy);
    float2 east = junctionAxis(plan.angle);
    float2 across = float2(-east.y, east.x);
    float2 wander = across * (28.0 * axialNoise(z + 8.0, 128, 55, frame))
        + east * (17.0 * axialNoise(z, 64, 56, frame));
    float2 center = anchor.xy + tangent * (travel / (1.0 + 0.018 * abs(travel)))
        + wander * smoothstep(0.0, 88.0, abs(travel));
    return float3(center, z);
}

struct WallSection {
    float2 point;
    float2 outward;
    float angle;
    float reliefFade;
};

float2 passageOpenings(float separation, float mainRadius, float sideRadius) {
    if (separation >= mainRadius + sideRadius) {
        return float2(0.0, 0.5 * tau);
    }
    if (separation <= mainRadius - sideRadius) {
        return float2(0.0);
    }
    float a = separation * separation + mainRadius * mainRadius - sideRadius * sideRadius;
    float b = mainRadius * mainRadius - separation * separation - sideRadius * sideRadius;
    return acos(clamp(float2(a / (2.0 * separation * mainRadius), b / (2.0 * separation * sideRadius)), -1.0, 1.0));
}

WallSection sampleWallSection(
    Junction junction, float mainRadius, float sideRadius, float rotation, float sample, bool side
) {
    float d = junction.separation;
    float inner = mainRadius - sideRadius;
    float outer = mainRadius + sideRadius;
    // The fillet tapers where one passage enters the other or the two fully separate.
    float roundness = smoothstep(inner, inner + 3.0, d) * (1.0 - smoothstep(outer - 6.0, outer, d));
    float filletRadius = 4.6 * roundness;
    float2 openings = passageOpenings(d, mainRadius + filletRadius, sideRadius + filletRadius);
    float stripWidth = 0.075 * roundness;
    float edge = min(sample, 1.0 - sample);
    if (edge < stripWidth) {
        // A circle tangent to both walls supplies the rounded ridge. Each mesh draws
        // half of that circle and uses the same midpoint for position and normal.
        float sign = side == (sample > 0.5) ? 1.0 : -1.0;
        float2 center = laneOffset(junction, 0u)
            + (mainRadius + filletRadius) * junctionAxis(junction.angle + sign * openings.x);
        float middle = 0.5 * (openings.x + openings.y);
        float turn = mix(middle, side ? openings.y : openings.x, edge / stripWidth);
        float angle = junction.angle + sign * turn;
        float2 outward = junctionAxis(angle);
        return { center - filletRadius * outward, outward, angle, 1.0 };
    }

    float t = (sample - stripWidth) / (1.0 - 2.0 * stripWidth);
    float sector = side ? mix(-openings.y, openings.y, t) : mix(openings.x, tau - openings.x, t);
    float angle = junction.angle * (side ? 1.0 : rotation) + sector;
    float2 outward = junctionAxis(angle);
    uint lane = uint(side);
    float2 point = laneOffset(junction, lane) + (side ? sideRadius : mainRadius) * outward;
    float otherRadius = side ? mainRadius : sideRadius;
    float clearance = abs(length(point - laneOffset(junction, 1u - lane)) - otherRadius);
    float seam = (1.0 - smoothstep(0.0, 4.0, clearance)) * smoothstep(0.0, inner, d);
    float shoulder = roundness > 0.0
        ? 1.0 - smoothstep(0.0, 0.04 * roundness, edge - stripWidth) : 0.0;
    float reliefFade = max(seam, shoulder);
    return { point, outward, angle, reliefFade };
}

vertex WallVertex wallVertex(
    uint id [[vertex_id]], uint instance [[instance_id]], constant FrameUniforms &frame [[buffer(0)]],
    constant CameraState &camera [[buffer(2)]], constant uint &sidePass [[buffer(3)]]
) {
    bool side = sidePass != 0u;
    uint row = id / (frame.spokesPerRing + 1u);
    uint spoke = id % (frame.spokesPerRing + 1u);
    float sample = float(spoke) / float(frame.spokesPerRing);
    int cell = int(floor(frame.blockOffset / junctionSpacing)) + int(instance) - (side ? 3 : 1);
    float cellZ = float(cell) * junctionSpacing;
    JunctionPlan plan = planJunction(cell, frame);
    if (side && plan.kind == JunctionKind::none) {
        return { float4(2.0, 2.0, 2.0, 1.0), float2(0.0), 0.0, 0.0, float3(0.0),
                 float3(0.0), float3(0.0), 0.0, 0.0, 0.0, 0.0, float2(0.0), 0.0 };
    }

    float midRadius = ringRadius(cellZ + junctionSpacing * 0.5, frame);
    float outgoingReach = armReach;
    if (side && frame.hallEarly != 0u && cellZ < frame.hallStart) {
        outgoingReach = clamp(frame.hallStart + 36.0 - cellZ - junctionSpacing, 1.0, armReach);
    }
    JunctionRing ring = wallRing(plan, midRadius, row, side, outgoingReach);
    float z = cellZ + ring.local;
    Junction junction = junctionProfile(plan, ring.local);
    float trunkRadius = passageRadius(z, ring.local, plan, frame);
    float branchRadius = trunkRadius * junction.branchScale;
    float inner = trunkRadius - branchRadius;
    float outer = trunkRadius + branchRadius;
    junction.separation = ring.contact == 1u ? inner : (ring.contact == 2u ? outer : junction.separation);
    WallSection section = sampleWallSection(junction, trunkRadius, branchRadius, ring.rotation, sample, side);
    float2 radial = section.outward;
    float stone = wallStoneCover(z, radial, frame);
    float2 point = section.point + radial * (1.0 - section.reliefFade) * wallRelief(z, section.angle, radial, stone, frame);
    float hall = side ? 0.0 : hallEnvelope(z, frame);
    if (hall > 0.0) {
        point = mix(point, hallCrossSection(radial), hall);
    }
    float3 origin = side ? armOrigin(z, ring.local, plan, frame) : routeBackbone(z, frame);
    float3 world = origin + float3(point, 0.0);
    float3 worldRadial = float3(radial, 0.0);
    float4 position = project(world, camera.pose, frame.resolution.x / frame.resolution.y);
    float reach = max(-ring.local, ring.local - junctionSpacing);
    float reachLimit = ring.local > junctionSpacing ? outgoingReach : armReach;
    float fade = 1.0 - smoothstep(0.77 * reachLimit, reachLimit, reach);
    return { position, radial, z, position.w, camera.pose.origin - world,
             -worldRadial, float3(-radial.y, radial.x, 0.0), world.y, section.reliefFade, fade, stone, world.xy, hall };
}

float surfaceNoise(float3 point, float pixelWidth, uint cellsPerBlock, uint channel, constant FrameUniforms &frame) {
    float scale = float(cellsPerBlock) / float(blockLength);
    float detail = 1.0 - smoothstep(0.23, 0.76, pixelWidth * scale);
    return mix(0.5, noise(point * scale, frame.block * cellsPerBlock, channelSeed(frame, channel)), detail);
}

#include "GrandHall.h"

struct GeologicalSurface {
    float3 albedo;
    float height;
};

GeologicalSurface sampleSoil(
    float3 point, float pixelWidth, constant FrameUniforms &frame, constant TunnelColors &colors
) {
    float patches = surfaceNoise(point, pixelWidth, 108, 21, frame);
    float grit = surfaceNoise(point + patches, pixelWidth, 1676, 22, frame);
    float grain = surfaceNoise(point, pixelWidth, 3436, 23, frame);
    float clods = surfaceNoise(point + 1.9 * patches, pixelWidth, 383, 24, frame);
    float soil = saturate(0.10 + 0.72 * clods + 0.32 * patches + 0.37 * (grit - 0.5));
    float pebbles = smoothstep(0.68, 0.84, 0.85 * clods + 0.15 * grit);
    TunnelTone dark = colors.first;
    TunnelTone light = colors.second;
    float3 albedo = mix(mix(dark.haze, light.haze, patches), mix(dark.light, light.light, patches), soil);
    albedo = mix(albedo, mix(dark.highlight, light.highlight, grain), 0.72 * pebbles);
    albedo *= mix(0.69, 1.22, grain);
    float height = 0.63 * clods + 0.22 * patches + 0.15 * grit + 0.035 * grain + 0.18 * pebbles;
    return { albedo, height };
}

struct RootMark {
    float coverage;
    float shadow;
    float relief;
};

float3 rootBark(float grain, float weathering) {
    float3 damp = float3(0.033, 0.016, 0.008);
    float3 dry = float3(0.149, 0.097, 0.056);
    return mix(damp, dry, smoothstep(0.18, 0.83, weathering)) * mix(0.59, 1.28, grain);
}

float rootBend(float t, float phase, float amplitude) {
    return amplitude * (0.74 * (sin(5.4 * t + phase) - sin(phase))
        + 0.22 * (sin(12.2 * t + phase) - sin(phase)));
}

void addRoot(
    thread RootMark &mark, float2 point, float length, float width, float phase, float bend, float aa
) {
    float t = point.x / length;
    float tip = 1.0 - smoothstep(0.83, 1.0, t);
    float taper = tip * pow(saturate(1.0 - t), 0.7);
    float embedded = smoothstep(-0.025, 0.052, t) * tip;
    float lateral = point.y - rootBend(saturate(t), phase, bend);
    float radius = width * taper * (1.0 + 0.13 * sin(19.0 * t + phase));
    float edge = abs(lateral);
    float stroke = (1.0 - smoothstep(max(0.0, radius - aa), radius + aa, edge))
        * min(1.0, radius / aa) * embedded;
    mark.shadow = max(mark.shadow, (1.0 - smoothstep(radius, radius + 0.17 + aa, edge)) * embedded);
    if (stroke > mark.coverage) {
        mark.coverage = stroke;
        float side = clamp(lateral / max(radius, aa), -1.0, 1.0);
        mark.relief = saturate(0.26 + 0.63 * sqrt(1.0 - side * side) - 0.29 * side);
    }
}

RootMark soilRoots(float angle, float z, float pixelWidth, constant FrameUniforms &frame) {
    // Each rooted patch fits in its cell and shares a seed across the flight's block boundaries.
    float2 grid = float2(angle * (6.0 / tau), z / 32.0);
    int2 cell = int2(floor(grid));
    uint ringCell = uint(cell.x + 6) % 6u;
    uint axialCell = frame.block * 16u + uint(cell.y);
    uint seed = hash(channelSeed(frame, 30) ^ (ringCell * 0x9e3779b9u) ^ (axialCell * 0x85ebca6bu));
    RootMark mark = { 0.0, 0.0, 0.0 };
    float visibility = (1.0 - smoothstep(0.45, 1.5, pixelWidth));
    // Keep the previous 22% of empty patches at the slider's midpoint.
    float emptyChance = 0.44 * (1.0 - frame.rootAmount) + 1.12 * max(0.0, 0.5 - frame.rootAmount);
    if (randomValue(seed) < emptyChance || visibility <= 0.0) {
        return mark;
    }

    float2 cellSize = float2(wallRadius * tau / 6.0, 32.0);
    float2 local = fract(grid) * cellSize;
    float2 origin = cellSize * 0.5 + float2(3.8, 5.4) *
        (float2(randomValue(seed + 1u), randomValue(seed + 2u)) - 0.5);
    float slant = mix(-0.44, 0.44, randomValue(seed + 3u));
    float2 axis = float2(sin(slant), cos(slant));
    float2 across = float2(axis.y, -axis.x);
    float length = mix(14.0, 22.0, randomValue(seed + 4u));
    float width = mix(0.29, 0.50, randomValue(seed + 5u));
    float phase = tau * randomValue(seed + 6u);
    float bend = mix(0.72, 1.9, randomValue(seed + 7u));
    float aa = clamp(pixelWidth * 0.48, 0.025, 0.32);
    float2 point = float2(dot(local - origin, axis) + length * 0.5, dot(local - origin, across));
    addRoot(mark, point, length, width, phase, bend, aa);

    float side = randomValue(seed + 8u) < 0.5 ? -1.0 : 1.0;
    for (uint branch = 0; branch < 3u; ++branch) {
        uint branchSeed = seed + 11u + branch * 5u;
        float join = 0.21 + float(branch) * 0.20 + 0.13 * randomValue(branchSeed);
        float2 junction = float2(join * length, rootBend(join, phase, bend));
        float branchTurn = side * mix(0.48, 0.86, randomValue(branchSeed + 1u));
        float2 direction = float2(cos(branchTurn), sin(branchTurn));
        float2 offset = point - junction;
        float2 p = float2(dot(offset, direction), dot(offset, float2(-direction.y, direction.x)));
        float branchLength = mix(4.7, 9.0, randomValue(branchSeed + 2u)) * (1.0 - 0.3 * float(branch));
        addRoot(mark, p, branchLength, width * (0.57 - 0.07 * float(branch)),
                tau * randomValue(branchSeed + 3u), side * 0.88, aa);
        side = -side;
    }

    // Taper any wisps that reach a patch boundary into the surrounding dirt.
    float2 border = min(local, cellSize - local);
    visibility *= smoothstep(0.0, 1.5, min(border.x, border.y));
    mark.coverage *= visibility;
    mark.shadow *= visibility;
    return mark;
}

float3 dirtWall(
    WallVertex in, float3 point, float pixelWidth, float3 lamp,
    constant FrameUniforms &frame, constant TunnelColors &colors
) {
    float3 normal = normalize(in.inward);
    float3 around = normalize(in.around);
    float3 forward = cross(around, normal);
    GeologicalSurface soil = sampleSoil(point, pixelWidth, frame, colors);

    // Sample height at fixed wall-space offsets so the relief stays stable while the camera moves.
    float step = 0.085;
    float3 aroundOffset = float3(-point.y, point.x, 0.0) * (step / wallRadius);
    float heightAround = sampleSoil(point + aroundOffset, pixelWidth, frame, colors).height;
    float heightForward = sampleSoil(point + float3(0.0, 0.0, step), pixelWidth, frame, colors).height;
    float3 slope = (heightAround - soil.height) * around + (heightForward - soil.height) * forward;
    normal = normalize(normal - slope / step);
    float diffuse = saturate(dot(normal, lamp));
    float3 earth = soil.albedo * (0.28 + 0.92 * diffuse);

    float angle = atan2(in.materialRadial.y, in.materialRadial.x);
    RootMark roots = soilRoots(angle, in.blockZ, pixelWidth, frame);
    if (roots.shadow > 0.0 || roots.coverage > 0.0) {
        float fibers = surfaceNoise(point * float3(3.1, 3.1, 1.0), pixelWidth * 2.0, 1327, 31, frame);
        float weathering = surfaceNoise(point, pixelWidth, 254, 40, frame);
        float3 wood = rootBark(fibers, weathering) * (0.53 + 0.74 * roots.relief)
            * (0.63 + 0.55 * saturate(dot(normalize(in.inward), lamp)));
        float dirtCover = 0.42 * smoothstep(0.63, 0.85, weathering * 0.57 + fibers * 0.43);
        earth = mix(earth * (1.0 - 0.30 * roots.shadow), mix(wood, earth, dirtCover), roots.coverage);
    }
    return earth;
}

// Match the mesh in TunnelRenderer. A cell has a main root and two possible offshoots.
constant uint rootSpokes = 9;
constant uint rootSections = 26;
constant uint rootsPerCell = 3;
constant float rootCellLength = 32.0;

struct RootCurve {
    float3 start;
    float3 end;
    float3 bend;
    float phase;
};

struct RootVertex {
    float4 position [[position]];
    float3 normal;
    float3 toEye;
    float3 bark;
    float z;
    float depth;
    uint seed [[flat]];
};

float3 rootAnchor(float angle, float z, float2 radial, float stone, constant FrameUniforms &frame) {
    float r = passageRadius(z, frame) + wallRelief(z, angle, radial, stone, frame) + 0.80;
    return float3(r * radial, z);
}

float3 rootCenter(RootCurve curve, float t) {
    float envelope = 4.0 * t * (1.0 - t);
    float2 knots = float2(sin(curve.phase + 11.7 * t) + 0.34 * cos(curve.phase + 27.0 * t),
                          sin(curve.phase + 9.3 * t) + 0.30 * cos(curve.phase + 22.5 * t));
    float3 point = mix(curve.start, curve.end, t) + envelope * (curve.bend + float3(knots * 0.63, 0.0));
    // Leave clearance above the flight even at the bottom of a sag or offshoot.
    point.y = max(point.y, 5.4 - 0.32 * abs(point.x));
    return point;
}

vertex RootVertex rootVertex(
    uint vertexID [[vertex_id]], uint instance [[instance_id]],
    constant FrameUniforms &frame [[buffer(0)]], constant CameraState &camera [[buffer(2)]]
) {
    const RootVertex hidden = { float4(2.0, 2.0, 2.0, 1.0), float3(0.0), float3(0.0), float3(0.0), 0.0, 0.0, 0u };
    int cell = int(floor(frame.blockOffset / rootCellLength)) - 1 + int(instance / rootsPerCell);
    uint worldCell = frame.block * 16u + uint(cell);
    uint seed = hash((worldCell * 0x85ebca6bu) ^ channelSeed(frame, 41));
    uint branch = instance % rootsPerCell;
    if (randomValue(seed) >= frame.rootAmount * 0.90
        || (branch == 2u && randomValue(seed + 3u) > 0.65)) {
        return hidden;
    }

    bool span = randomValue(seed + 1u) < 0.26;
    float fromZ = (float(cell) + mix(0.22, 0.66, randomValue(seed + 4u))) * rootCellLength;
    if (hallEnvelope(fromZ + 10.0, frame) > 0.15) {
        return hidden;
    }
    Junction junction = junctionAt(fromZ, frame);
    Junction endJunction = junctionAt(fromZ + 20.0, frame);
    // Leave the mouths clear and anchor freestanding roots inside the passage the camera takes.
    if (junction.separation > 1.0 || endJunction.separation > 1.0) {
        float radiusStart = passageRadius(fromZ, frame);
        float radiusEnd = passageRadius(fromZ + 20.0, frame);
        bool separate = junction.separation > (1.0 + junction.branchScale) * radiusStart + 5.0
                     && endJunction.separation > (1.0 + endJunction.branchScale) * radiusEnd + 5.0;
        if (!separate) {
            return hidden;
        }
    }
    float side = randomValue(seed + 5u) < 0.5 ? -1.0 : 1.0;
    float angle = span ? mix(0.56, 1.05, randomValue(seed + 6u)) : mix(0.52, 2.62, randomValue(seed + 6u));
    float startAngle = side < 0.0 ? 0.5 * tau - angle : angle;
    float toZ = fromZ + mix(3.0, 14.0, randomValue(seed + 7u));
    float endAngle = mix(0.57, 1.04, randomValue(seed + 8u));
    endAngle = side < 0.0 ? endAngle : 0.5 * tau - endAngle;
    float2 fromRadial = float2(cos(startAngle), sin(startAngle));
    float2 toRadial = float2(cos(endAngle), sin(endAngle));
    float fromStone = wallStoneCover(fromZ, fromRadial, frame);
    float toStone = span ? wallStoneCover(toZ, toRadial, frame) : 0.0;
    // A spanning root needs soil at both ends. Its offshoots follow the same decision.
    if (max(fromStone, toStone) > 0.35) {
        return hidden;
    }
    float3 start = rootAnchor(startAngle, fromZ, fromRadial, fromStone, frame);
    float3 end = span
        ? rootAnchor(endAngle, toZ, toRadial, toStone, frame)
        : float3(start.x * 0.68 - side * mix(0.4, 3.0, randomValue(seed + 8u)),
                 max(5.6, start.y - mix(4.3, 10.2, randomValue(seed + 9u))), toZ);
    float sag = span ? min(2.6, max(0.0, min(start.y, end.y) - 7.6)) : 0.82;
    float3 bend = float3(mix(-1.6, 1.6, randomValue(seed + 10u)), -sag,
                        mix(-5.8, 5.8, randomValue(seed + 11u)));
    RootCurve curve = { start, end, bend, tau * randomValue(seed + 12u) };

    float baseWidth = mix(0.22, 0.54, randomValue(seed + 13u));
    if (branch != 0u) {
        seed = hash(seed + branch * 19u);
        float join = mix(0.23, 0.43, randomValue(seed)) + 0.25 * float(branch - 1u);
        start = rootCenter(curve, join);
        end = start + float3(mix(-3.6, 3.6, randomValue(seed + 1u)),
                             -mix(1.8, 5.7, randomValue(seed + 2u)),
                             mix(2.0, 6.3, randomValue(seed + 3u)));
        end.y = max(4.8, end.y);
        bend = float3(mix(-1.1, 1.1, randomValue(seed + 4u)), -0.24, 0.48);
        curve = { start, end, bend, tau * randomValue(seed + 5u) };
        baseWidth *= mix(0.32, 0.51, randomValue(seed + 6u));
    }

    float t = float(vertexID / (rootSpokes + 1u)) / float(rootSections);
    float turn = float(vertexID % (rootSpokes + 1u)) * (tau / float(rootSpokes));
    float3 center = rootCenter(curve, t);
    float3 direction = rootCenter(curve, min(t + 0.012, 1.0)) - rootCenter(curve, max(t - 0.012, 0.0));
    TunnelFrame tunnel = tunnelFrame(center.z, frame);
    float3 tangent = normalize(direction.x * tunnel.right + direction.y * tunnel.up + direction.z * tunnel.forward);
    float3 first = normalize(cross(tangent, span && branch == 0u ? tunnel.up : tunnel.right));
    float3 outward = cos(turn) * first + sin(turn) * cross(tangent, first);
    float taper = span && branch == 0u ? mix(1.0, 0.58, t) : 0.035 + 0.965 * pow(1.0 - t, 0.71);
    float knots = 1.0 + 0.13 * sin(curve.phase + 21.0 * t) + 0.07 * cos(12.0 * t + 2.0 * turn);
    float scale = junction.route == 1u && junction.separation > 1.0 ? junction.branchScale : 1.0;
    float2 offset = laneOffset(junctionAt(center.z, frame), junction.route) + center.xy * scale;
    float3 world = inTunnelPlane(tunnel, offset) + outward * (baseWidth * taper * knots);
    float4 position = project(world, camera.pose, frame.resolution.x / frame.resolution.y);
    float3 bark = float3(3.2 * float2(cos(turn), sin(turn)), t * length(curve.end - curve.start));
    return { position, outward, camera.pose.origin - world, bark, center.z, position.w, seed };
}

fragment float4 rootFragment(
    RootVertex in [[stage_in]], constant FrameUniforms &frame [[buffer(0)]],
    constant TunnelColors &colors [[buffer(1)]]
) {
    float span = in.z - frame.blockOffset;
    float fade = exp(-0.0068 * in.depth) * (1.0 - smoothstep(235.0, 295.0, span));
    float3 fiberPoint = in.bark * float3(2.8, 2.8, 0.94);
    float detail = 1.0 - smoothstep(0.35, 1.4, length(fwidth(fiberPoint)));
    float fibers = mix(0.5, noise(fiberPoint, 0, in.seed), detail);
    float weathering = noise(in.bark * float3(0.47, 0.47, 0.39), 0, in.seed + 1u);
    float3 bark = rootBark(fibers, weathering);
    float3 normal = normalize(in.normal);
    float3 lamp = normalize(in.toEye + float3(-7.0, 11.0, 0.0));
    float diffuse = 0.35 + 0.95 * saturate(dot(normal, lamp));
    float3 color = mix(colors.night * 0.6, colors.night + bark * (diffuse * colors.glow), fade);
    return float4(color / (1.0 + 0.42 * color), 1.0);
}

constant int stoneCellsAround = 14;
constant uint stoneCellsPerBlock = 87;

struct StoneFace {
    float2 first;
    float2 second;
    uint firstSeed;
    uint secondSeed;
};

StoneFace nearestStoneFaces(float2 point, constant FrameUniforms &frame) {
    int2 current = int2(floor(point));
    float2 local = fract(point);
    float nearest = 10.0;
    float nextNearest = 10.0;
    StoneFace faces = { float2(0), float2(0), 0u, 0u };

    // Wrap the sites around the tunnel. Two neighboring sites define each fracture plane.
    uint seed = channelSeed(frame, 32);
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            int2 cell = current + int2(x, y);
            uint ringCell = uint(cell.x + stoneCellsAround) % uint(stoneCellsAround);
            uint axialCell = frame.block * stoneCellsPerBlock + uint(cell.y);
            uint key = hash(seed ^ (ringCell * 0x9e3779b9u) ^ (axialCell * 0x85ebca6bu));
            float2 jitter = float2(key & 65535u, key >> 16) / 65536.0;
            float2 site = float2(x, y) + 0.12 + 0.76 * jitter - local;
            float distance = dot(site, site);
            if (distance < nearest) {
                nextNearest = nearest;
                nearest = distance;
                faces.second = faces.first;
                faces.secondSeed = faces.firstSeed;
                faces.first = site;
                faces.firstSeed = key;
            } else if (distance < nextNearest) {
                nextNearest = distance;
                faces.second = site;
                faces.secondSeed = key;
            }
        }
    }
    return faces;
}

constant int gemstoneCellsAround = 12;
constant uint gemstoneCellsPerBlock = 52;
constant uint gemstoneTypeCount = 6;

struct Gemstone {
    float3 tint;
    float aspect;
};

constant Gemstone gemstones[gemstoneTypeCount] = {
    { float3(0.63, 0.024, 0.068), 1.20 }, // Ruby
    { float3(0.017, 0.47, 0.20),  1.63 }, // Emerald
    { float3(0.026, 0.16, 0.69),  1.10 }, // Sapphire
    { float3(0.37, 0.085, 0.57),  1.57 }, // Amethyst
    { float3(0.69, 0.37, 0.048),  1.41 }, // Citrine
    { float3(0.44, 0.59, 0.67),  1.72 }  // Clear quartz
};

float3 shadeCrystal(
    float3 rock, float2 offset, float2 size, float turn, float3 tint, float pixelWidth,
    float3 normal, float3 around, float3 forward, float3 eye, float3 lamp
) {
    float2 axis = float2(cos(turn), sin(turn));
    float2 across = float2(-axis.y, axis.x);
    float2 local = float2(dot(offset, axis), dot(offset, across)) / size;
    const float2 rightEdge = float2(0.5, 0.8660254);
    const float2 leftEdge = float2(-0.5, 0.8660254);
    float3 planes = float3(local.x, dot(local, rightEdge), dot(local, leftEdge));
    float3 distances = abs(planes);
    float outline = max(distances.x, max(distances.y, distances.z));
    float aa = clamp(0.55 * pixelWidth / size.x, 0.008, 0.65);
    if (outline >= 1.16 + aa) {
        return rock;
    }
    // The hexagonal sides and two planes across the crown catch light at different angles.
    float2 bevel = float2(sign(planes.x), 0.0);
    if (outline > distances.x) {
        bevel = distances.y > distances.z ? sign(planes.y) * rightEdge : sign(planes.z) * leftEdge;
    }
    float crown = smoothstep(-aa, aa, local.x + 0.53 * local.y + 0.16);
    float onBevel = smoothstep(0.55 - aa, 0.55 + aa, outline);
    float2 slope = mix(mix(float2(-0.21, -0.08), float2(0.12, 0.22), crown),
                       0.88 * normalize(bevel / size + float2(0.0001)), onBevel);
    float2 surfaceSlope = axis * slope.x + across * slope.y;
    float3 facetNormal = normalize(normal + surfaceSlope.x * around + surfaceSlope.y * forward);
    float diffuse = saturate(dot(facetNormal, lamp));
    float alignment = saturate(dot(facetNormal, normalize(2.0 * eye + lamp)));
    float sheen = pow(alignment, 22.0);
    float glint = pow(alignment, 42.0);

    // A concentrated reflection on each facet gives the moving lamp a small, sharp point of light.
    float2 crownPoint = mix(float2(-0.25, -0.08), float2(0.22, 0.08), crown);
    float2 sparkleOffset = local - mix(crownPoint, 0.76 * bevel, onBevel);
    float2 diagonals = abs(float2(sparkleOffset.x + sparkleOffset.y, sparkleOffset.x - sparkleOffset.y)) * 0.7071;
    float core = 1.0 - smoothstep(0.026, 0.092 + 0.45 * aa, length(sparkleOffset));
    float rays = (1.0 - smoothstep(0.005, 0.024 + 0.5 * aa, min(diagonals.x, diagonals.y)))
        * (1.0 - smoothstep(0.035, 0.21, max(diagonals.x, diagonals.y)));
    float sparkle = (core + 0.52 * rays) * (1.0 - smoothstep(0.20, 0.55, pixelWidth / size.x));
    float grazing = 1.0 - saturate(dot(facetNormal, eye));
    float fresnel = 0.055 + 0.34 * grazing * grazing * grazing;
    float3 body = tint * (0.30 + 0.83 * diffuse) * mix(1.06, 0.67, onBevel);
    float3 highlight = sheen * (float3(0.51, 0.49, 0.44) + 0.42 * sqrt(tint))
        + glint * (0.46 + 2.8 * sparkle) * float3(1.0, 0.98, 0.93);
    float3 crystal = body + highlight + fresnel * (0.11 + 0.28 * tint);
    float detail = 1.0 - smoothstep(0.26, 1.12, pixelWidth / size.x);
    float coverage = detail * (1.0 - smoothstep(1.0 - aa, 1.0 + aa, outline));
    float recess = detail * (1.0 - smoothstep(1.04 - aa, 1.16 + aa, outline));
    return mix(rock * (1.0 - 0.42 * recess), crystal, coverage);
}

float3 addGemstones(
    float3 rock, float angle, float z, float pixelWidth, float3 normal, float3 around,
    float3 forward, float3 toEye, float3 lamp, constant FrameUniforms &frame
) {
    if (frame.gemstoneAmount <= 0.0 || pixelWidth >= 1.28) {
        return rock;
    }
    const float2 cellSize = float2(wallRadius * tau / float(gemstoneCellsAround),
                                   float(blockLength) / float(gemstoneCellsPerBlock));
    float2 grid = float2(angle * (float(gemstoneCellsAround) / tau), z / cellSize.y);
    int2 cell = int2(floor(grid));
    uint ringCell = uint(cell.x + gemstoneCellsAround) % uint(gemstoneCellsAround);
    uint axialCell = frame.block * gemstoneCellsPerBlock + uint(cell.y);
    uint seed = hash(channelSeed(frame, 64) ^ (ringCell * 0x9e3779b9u) ^ (axialCell * 0x85ebca6bu));
    // Halfway keeps the original density. Higher settings reveal additional pockets in place.
    float density = frame.gemstoneAmount * mix(0.04, 0.40, frame.gemstoneAmount);
    if (randomValue(seed) >= density) {
        return rock;
    }

    // Each pocket fits inside its cell. Both its position and mineral stay fixed as the camera passes.
    float2 center = 0.44 + 0.12 * float2(randomValue(seed + 1u), randomValue(seed + 2u));
    float2 offset = (fract(grid) - center) * cellSize;
    float distanceSquared = dot(offset, offset);
    if (distanceSquared >= 16.0) {
        return rock;
    }
    Gemstone gem = gemstones[uint(float(gemstoneTypeCount) * randomValue(seed + 3u))];
    float turn = tau * randomValue(seed + 4u);
    float size = mix(0.53, 1.14, randomValue(seed + 5u));
    float length = size * gem.aspect * mix(0.90, 1.11, randomValue(seed + 6u));
    float3 eye = normalize(toEye);
    float3 surface = shadeCrystal(rock, offset, float2(size, length), turn, gem.tint,
                                  pixelWidth, normal, around, forward, eye, lamp);
    if (randomValue(seed + 7u) < 0.68) {
        float2 offsetToShard = float2(cos(turn), sin(turn)) * (size + 0.50)
            + float2(-sin(turn), cos(turn)) * mix(-0.74, 0.74, randomValue(seed + 8u));
        float shardSize = size * mix(0.37, 0.58, randomValue(seed + 9u));
        surface = shadeCrystal(surface, offset - offsetToShard, float2(shardSize, 1.53 * shardSize), turn - 0.64,
                               0.83 * gem.tint, pixelWidth, normal, around, forward, eye, lamp);
    }
    return mix(surface, rock, smoothstep(13.0, 16.0, distanceSquared));
}

float3 stoneWall(
    WallVertex in, float3 point, float pixelWidth, float3 lamp, float3 meshNormal,
    constant FrameUniforms &frame, constant TunnelColors &colors
) {
    float weathering = surfaceNoise(point, pixelWidth, 231, 33, frame);
    float chip = surfaceNoise(point, pixelWidth, 843, 34, frame);
    float grain = surfaceNoise(point + 0.35 * chip, pixelWidth, 2683, 35, frame);
    float compression = surfaceNoise(point, pixelWidth, 46, 36, frame);
    float angle = atan2(in.materialRadial.y, in.materialRadial.x);
    float2 grid = float2(angle * (float(stoneCellsAround) / tau),
                         in.blockZ * (float(stoneCellsPerBlock) / float(blockLength)));
    grid += float2(0.67 * compression + 0.10 * weathering,
                   0.81 * sin(angle + 1.2) + 0.73 * compression + 0.12 * weathering);
    StoneFace face = nearestStoneFaces(grid, frame);
    float2 separation = face.second - face.first;
    float line = (dot(face.second, face.second) - dot(face.first, face.first)) * (0.5 / length(separation));
    float fracture = max(0.0, line + 0.034 * (chip - 0.5));
    float aa = clamp(pixelWidth * 0.074, 0.006, 0.12);
    uint seam = face.firstSeed ^ face.secondSeed;
    float joint = mix(0.07, 0.93, smoothstep(0.18, 0.83, randomValue(seam + 2u)));
    float edge = 1.0 - smoothstep(0.012, 0.094 + aa, fracture);
    float crease = joint * (1.0 - smoothstep(0.0, 0.031 + aa, fracture));
    // Some neighboring faces stay nearly flush, as in one slab of fractured bedrock.
    float faceBlend = 0.5 * (1.0 - joint) * (1.0 - smoothstep(0.0, 0.19, fracture));

    float3 inward = normalize(in.inward);
    float3 around = normalize(in.around);
    float3 forward = cross(around, inward);
    meshNormal *= dot(meshNormal, inward) < 0.0 ? -1.0 : 1.0;
    float3 normal = mix(inward, meshNormal, 0.42);
    float2 nearSlope = float2(randomValue(face.firstSeed + 3u), randomValue(face.firstSeed + 8u)) - 0.5;
    float2 farSlope = float2(randomValue(face.secondSeed + 3u), randomValue(face.secondSeed + 8u)) - 0.5;
    float2 slope = mix(nearSlope, farSlope, faceBlend) + 0.46 * edge * joint * normalize(separation);
    normal = normalize(normal + slope.x * around + slope.y * forward);
    float diffuse = saturate(dot(normal, lamp));

    float strata = fract(in.elevation * 0.87 + 0.85 * compression + 0.38 * weathering + 0.14 * chip);
    float layering = (smoothstep(0.18, 0.28, strata) * (1.0 - smoothstep(0.47, 0.94, strata)) - 0.30)
        * (1.0 - smoothstep(0.21, 1.25, pixelWidth));
    float rockTint = mix(randomValue(face.firstSeed + 14u), randomValue(face.secondSeed + 14u), faceBlend);
    float exposure = saturate(0.44 + 0.57 * (chip - 0.5) + 0.48 * (weathering - 0.5) + 0.16 * layering);
    bool mixed = frame.wallMaterial == WallMaterial::dirtAndStone;
    TunnelTone first = mixed ? colors.rockFirst : colors.first;
    TunnelTone second = mixed ? colors.rockSecond : colors.second;
    float3 shadow = mix(first.haze, second.haze, rockTint);
    float3 lit = mix(first.light, second.light, rockTint);
    float3 quartz = mix(first.highlight, second.highlight, rockTint);
    float3 rock = mix(shadow, lit, exposure);
    rock = mix(rock, quartz, 0.41 * smoothstep(0.53, 0.88, chip * 0.57 + grain * 0.43));
    rock *= mix(0.61, 1.34, grain) * (1.0 - 0.60 * crease) * (0.37 + 0.97 * diffuse);

    // Expand the two sets of cracks in opposite directions from the original gold/silver boundary.
    // The sets stay disjoint at full strength and match the previous placement at the midpoint.
    float ore = randomValue(seam);
    float goldDistance = fract(0.20 - ore);
    float silverDistance = fract(ore - 0.20);
    bool hasGold = goldDistance > 0.0 && goldDistance <= 0.40 * frame.goldAmount;
    bool hasSilver = silverDistance < 0.44 * frame.silverAmount;
    if (hasGold || hasSilver) {
        float3 gold = float3(0.96, 0.54, 0.12);
        float3 silver = float3(0.73, 0.82, 0.87);
        float width = mix(0.015, 0.037, randomValue(seam + 1u)) * mix(0.53, 1.24, weathering);
        float strand = (1.0 - smoothstep(max(0.0, width - aa), width + aa, fracture)) * min(1.0, width / aa);
        float deposits = smoothstep(0.25, 0.52, weathering * 0.62 + chip * 0.38);
        float glint = smoothstep(0.39, 0.78, grain) * (1.0 - smoothstep(0.0, width, fracture));
        float reflected = pow(saturate(dot(normal, normalize(normalize(in.toEye) + lamp))), 18.0);
        float3 metal = (hasGold ? gold : silver)
            * (0.36 + 0.52 * diffuse + 0.34 * grain + glint * (0.25 + 0.85 * reflected));
        rock = mix(rock, metal, strand * deposits);
    }
    return addGemstones(rock, angle, in.blockZ, pixelWidth, normal, around, forward, in.toEye, lamp, frame);
}

float3 geologicalWall(WallVertex in, constant FrameUniforms &frame, constant TunnelColors &colors) {
    // Cylindrical coordinates keep these textures anchored to the same wall as the flight advances.
    float3 point = float3(wallRadius * normalize(in.materialRadial), in.blockZ);
    float pixelWidth = max(length(dfdx(point)), length(dfdy(point)));
    float3 lamp = normalize(in.toEye + float3(-7.0, 11.0, 0.0));
    if (frame.wallMaterial == WallMaterial::dirt) {
        return dirtWall(in, point, pixelWidth, lamp, frame, colors);
    }
    // Read derivatives before picking a material, since nearby fragments may pick different ones.
    float3 meshNormal = normalize(cross(dfdx(in.toEye), dfdy(in.toEye)));
    float stone = saturate(in.stoneCover);
    if (stone <= 0.001) {
        return dirtWall(in, point, pixelWidth, lamp, frame, colors);
    }
    float3 rock = stoneWall(in, point, pixelWidth, lamp, meshNormal, frame, colors);
    if (stone >= 0.999) {
        return rock;
    }
    return mix(dirtWall(in, point, pixelWidth, lamp, frame, colors), rock, stone);
}

float3 wallColor(WallVertex in, constant FrameUniforms &frame, constant TunnelColors &colors) {
    float z = in.blockZ;
    float shoulder = saturate(in.junctionCrease);
    float shade = 1.0 - 0.12 * shoulder;
    if (frame.wallMaterial != WallMaterial::light) {
        float fade = in.armFade * exp(-0.0068 * in.depth) * (1.0 - smoothstep(235.0, 295.0, z - frame.blockOffset));
        float architecture = smoothstep(0.08, 0.92, in.hall);
        float3 rock = architecture < 1.0 ? geologicalWall(in, frame, colors) : float3(0.0);
        float3 color = mix(colors.night * 0.6, colors.night + rock * (colors.glow * shade), fade);
        if (frame.hallSeed != 0u) {
            float3 world(in.worldXY, z);
            float3 dx = dfdx(world);
            float3 dy = dfdy(world);
            if (architecture > 0.0) {
                float3 room = hallAtmosphere(hallWallLight(in, world, dx, dy, frame), in.toEye, in.depth, colors);
                color = mix(color, room, architecture);
            }
        }
        return color / (1.0 + 0.42 * color);
    }
    float twist = 0.44 * axialNoise(z, 128, 11, frame) + 0.22 * axialNoise(z + 24.0, 64, 12, frame);
    float angle = atan2(in.materialRadial.y, in.materialRadial.x) + twist;
    float2 ring = float2(cos(angle), sin(angle));

    float cloud = noise(float3(ring * 3.4, z / 64.0), frame.block * 8u, channelSeed(frame, 13));
    float grain = noise(float3(ring * 8.5 + 3.8, z / 32.0), frame.block * 16u, channelSeed(frame, 14));
    float haze = noise(float3(ring * 1.8 - 2.7, z / 256.0), frame.block * 2u, channelSeed(frame, 15));
    float density = smoothstep(0.24, 0.82, cloud * 0.55 + haze * 0.27 + grain * 0.18);

    float warped = angle + 0.51 * (cloud - 0.5) + 0.13 * (grain - 0.5);
    float current = 5.0 * warped + phase(z, 256.0) + 3.0 * haze;
    float threads = abs(sin(current));
    float filament = exp(-5.8 * threads) * smoothstep(0.25, 0.76, density);
    float halo = exp(-1.9 * threads) * density;

    float foldPhase = phase(z, 64.0) + 2.6 * sin(2.0 * warped) + 3.0 * cloud;
    float fold = 0.5 + 0.5 * cos(foldPhase);
    float wisps = pow(fold, 5.0) * smoothstep(0.41, 0.86, density);
    float arc = pow(fold, 18.0) * smoothstep(0.51, 0.85, density);

    float hue = saturate(0.15 + 0.7 * haze + 0.35 * sin(2.0 * angle - phase(z, 512.0)));
    float3 night = colors.night;
    float3 nebula = mix(colors.first.haze, colors.second.haze, hue);
    float3 light = mix(colors.first.light, colors.second.light, hue);
    float3 core = mix(colors.first.highlight, colors.second.highlight, hue);

    float distanceFog = in.armFade * exp(-0.0095 * in.depth) * (1.0 - smoothstep(235.0, 295.0, z - frame.blockOffset));
    float filamentContrast = 1.0 - 0.45 * shoulder;
    float3 wall = nebula * (0.09 + 0.68 * density * density + 0.36 * halo)
        + filamentContrast * (light * (0.32 * filament + 0.28 * wisps) + core * 0.25 * arc);
    float3 color = mix(night * 0.6, night + wall * (colors.glow * shade), distanceFog);
    return color / (1.0 + 0.42 * color);
}

fragment float4 wallFragment(
    WallVertex in [[stage_in]], constant FrameUniforms &frame [[buffer(0)]],
    constant TunnelColors &colors [[buffer(1)]]
) {
    return float4(wallColor(in, frame, colors), 1.0);
}

fragment float4 solidHallWallFragment(
    WallVertex in [[stage_in]], constant FrameUniforms &frame [[buffer(0)]],
    constant TunnelColors &colors [[buffer(1)]]
) {
    if (in.hall < 0.92) {
        discard_fragment();
    }
    return float4(wallColor(in, frame, colors), 1.0);
}

struct WallLayers {
    float4 accumulation [[color(0)]];
    float opacity [[color(1)]];
};

fragment WallLayers translucentWallFragment(
    WallVertex in [[stage_in]], constant FrameUniforms &frame [[buffer(0)]],
    constant TunnelColors &colors [[buffer(1)]],
    depth2d<float, access::read> wallDepth [[texture(0)]],
    depth2d<float, access::read> solidDepth [[texture(1)]]
) {
    uint2 pixel = uint2(in.position.xy);
    if (in.hall >= 0.92 || (hasSolidDetails(frame) && in.position.z > solidDepth.read(pixel))) {
        discard_fragment();
    }
    float nearest = wallDepth.read(pixel);
    bool front = in.position.z <= nearest + 2e-7;
    float frontDistance = (farPlane * nearPlane) / (farPlane - nearest * (farPlane - nearPlane));
    // Favor the nearest wall and let deeper walls contribute as transparency increases.
    float weight = front ? 1.0 : frame.wallTransparency / (1.0 + 0.009 * max(0.0, in.depth - frontDistance));
    float structure = smoothstep(0.25, 0.92, in.hall);
    float opacity = mix(1.0 - frame.wallTransparency, 1.0, structure);
    weight = max(weight, structure);
    float contribution = opacity * weight;
    float3 color = wallColor(in, frame, colors);
    if (structure > 0.0) {
        // Undo the translucent detail boost as the rock settles into solid masonry.
        float3 night = colors.night * 0.6;
        float3 background = night / (1.0 + 0.42 * night);
        float correction = (1.0 - frame.wallTransparency) / (1.0 - 0.78 * frame.wallTransparency);
        color = mix(background, color, mix(1.0, correction, structure));
    }
    return { float4(color * contribution, contribution), opacity };
}

vertex float4 wallCompositeVertex(uint id [[vertex_id]]) {
    float2 corner = float2(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0);
    return float4(corner, 0.0, 1.0);
}

fragment float4 wallCompositeFragment(
    float4 position [[position]], texture2d<float, access::read> accumulation [[texture(0)]],
    texture2d<float, access::read> transmission [[texture(1)]],
    constant FrameUniforms &frame [[buffer(0)]], constant TunnelColors &colors [[buffer(1)]]
) {
    uint2 pixel = uint2(position.xy);
    float4 layers = accumulation.read(pixel);
    float coverage = 1.0 - transmission.read(pixel).r;
    float3 farWall = colors.night * 0.6;
    float3 background = farWall / (1.0 + 0.42 * farWall);
    float3 light = max(float3(0.0), layers.rgb / max(layers.a, 1e-5) - background);
    // Keep wall detail visible as the surface becomes less opaque.
    float retainedLight = 1.0 - 0.78 * frame.wallTransparency;
    light *= retainedLight / (1.0 - frame.wallTransparency);
    return float4((background + light) * coverage, coverage);
}

constant float2 corners[6] = {
    float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0),
    float2(-1.0, 1.0), float2(1.0, -1.0), float2(1.0, 1.0)
};

vertex ParticleVertex particleVertex(
    uint id [[vertex_id]],
    uint particle [[instance_id]],
    constant FrameUniforms &frame [[buffer(0)]],
    constant TunnelColors &colors [[buffer(1)]],
    constant CameraState &cameraState [[buffer(2)]]
) {
    // Each particle belongs to a fixed world cell. A cell is recycled outside the visible range.
    int cell = int(floor(frame.blockOffset / 2.0)) - 4 + int(particle / frame.specksPerCell);
    uint worldCell = frame.block * (blockLength / 2u) + uint(cell);
    uint slot = particle % frame.specksPerCell;
    uint seed = hash((worldCell * 0x85ebca6bu) ^ (slot * 0x9e3779b9u) ^ channelSeed(frame, 16));
    float z = (float(cell) + randomValue(seed + 1u)) * 2.0;
    float angle = tau * randomValue(seed + 2u);
    float fraction = sqrt(randomValue(seed + 3u)) * 0.87 + 0.05;
    TunnelFrame tunnel = tunnelFrame(z, frame);
    Junction junction = junctionAt(z, frame);
    float r = passageRadius(z, frame);
    uint lane = uint(junction.separation >= r && randomValue(seed + 7u) > 0.5);
    float scale = lane == 0u ? 1.0 : junction.branchScale;
    float2 radial = float2(cos(angle), sin(angle));
    float stone = wallStoneCover(z, radial, frame);
    float relief = wallRelief(z, angle, radial, stone, frame);
    float2 crossSection = laneOffset(junction, lane) + (r + relief) * fraction * scale * radial;
    float hall = hallEnvelope(z, frame);
    if (hall > 0.0) {
        crossSection = mix(crossSection, fraction * hallCrossSection(radial), hall);
    }
    float3 point = inTunnelPlane(tunnel, crossSection);

    TunnelFrame camera = cameraState.pose;
    float aspect = frame.resolution.x / frame.resolution.y;
    float4 head = project(point, camera, aspect);
    float2 uv = corners[id];
    if (head.w < 1.2 || head.w > 266.0) {
        return { float4(2.0, 2.0, 2.0, 1.0), uv, float3(0.0), 0.0 };
    }

    float4 tail = project(point + 1.1 * camera.forward, camera, aspect);
    float2 ndc = head.xy / head.w;
    float2 direction = (ndc - tail.xy / tail.w) * float2(aspect, 1.0);
    float motion = length(direction);
    float2 along = motion > 0.00001 ? direction / motion : float2(1.0, 0.0);
    float2 across = float2(-along.y, along.x);
    float width = clamp((0.026 + 0.032 * randomValue(seed + 4u)) / head.w, 1.0 / frame.resolution.y, 0.006);
    float length = width + min(motion * 0.74, 0.023);
    float2 offset = uv.x * length * along + uv.y * width * across;
    head.xy += offset / float2(aspect, 1.0) * head.w;

    float tint = randomValue(seed + 5u);
    float3 color = mix(colors.first.speck, colors.second.speck, tint);
    if (frame.wallMaterial == WallMaterial::dirtAndStone) {
        color = mix(color, mix(colors.rockFirst.speck, colors.rockSecond.speck, tint), stone);
    }
    color = mix(color, float3(0.62, 0.38, 0.16), hall);
    // Fade at both ends of the visible span before cells enter or leave the particle list.
    float axialDistance = z - frame.blockOffset;
    float spanFade = smoothstep(-6.0, 0.0, axialDistance) * (1.0 - smoothstep(240.0, 295.0, axialDistance));
    float fade = spanFade * smoothstep(1.2, 6.5, head.w) * (1.0 - smoothstep(95.0, 266.0, head.w));
    return { head, uv, color, fade * (0.12 + 0.46 * pow(randomValue(seed + 6u), 2.0)) };
}

float3 particleLight(ParticleVertex in) {
    float2 point = in.uv;
    float beam = exp(-4.7 * point.y * point.y - 3.6 * point.x * point.x);
    beam *= 1.0 - smoothstep(0.58, 1.0, max(abs(point.x), abs(point.y)));
    float spark = exp(-48.0 * (point.x - 0.14) * (point.x - 0.14) - 24.0 * point.y * point.y);
    return in.color * in.intensity * (0.64 * beam + 0.5 * spark);
}

fragment float4 particleFragment(ParticleVertex in [[stage_in]]) {
    return float4(particleLight(in), 0.0);
}

fragment float4 translucentParticleFragment(
    ParticleVertex in [[stage_in]], constant FrameUniforms &frame [[buffer(0)]],
    depth2d<float, access::read> wallDepth [[texture(0)]],
    depth2d<float, access::read> solidDepth [[texture(1)]]
) {
    uint2 pixel = uint2(in.position.xy);
    if (hasSolidDetails(frame) && in.position.z > solidDepth.read(pixel)) {
        discard_fragment();
    }
    float nearest = wallDepth.read(pixel);
    float transmission = in.position.z <= nearest ? 1.0 : frame.wallTransparency;
    return float4(particleLight(in) * transmission, 0.0);
}
