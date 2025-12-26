#include <metal_stdlib>
using namespace metal;

struct VertexIn {
    float2 position [[attribute(0)]];
};

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

float chessboard(float2 uv, float size, int mode) {
    float yBars = step(size * 2.0, fmod(uv.y * 2.0, size * 4.0));
    float xBars = step(size * 2.0, fmod(uv.x * 2.0, size * 4.0));
    
    if (mode == 0) {
        return yBars;
    } else if (mode == 1) {
        return xBars;
    } else {
        return abs(yBars - xBars);
    }
}

float halfColor(float2 uv) {
    if (uv.y > 0.5) {
        return 1.0;
    } else {
        return 0.0;
    }
}

float superellipseCornerSDF(float2 p, float r, float n) {
    p = abs(p);
    float v = pow(pow(p.x, n) + pow(p.y, n), 1.0 / n);
    return v - r;
}

float roundedRectSDF(float2 p, float2 center, float width, float height, float cornerRadius, float n, float dpr) {
    p -= center;
    float cr = cornerRadius * dpr;
    float2 d = abs(p) - float2(width * dpr, height * dpr) * 0.5;
    float dist;
    
    if (d.x > -cr && d.y > -cr) {
        float2 cornerCenter = sign(p) * (float2(width * dpr, height * dpr) * 0.5 - float2(cr));
        float2 cornerP = p - cornerCenter;
        dist = superellipseCornerSDF(cornerP, cr, n);
    } else {
        dist = min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
    }
    
    return dist;
}

float2 getCoverUV(float2 uv, float canvasAspect, float textureAspect) {
    if (canvasAspect > textureAspect) {
        float scale = textureAspect / canvasAspect;
        uv.y = uv.y * scale + 0.5 - 0.5 * scale;
    } else {
        float scale = canvasAspect / textureAspect;
        uv.x = uv.x * scale + 0.5 - 0.5 * scale;
    }
    return uv;
}

float mainSDF(float2 p2, float2 p, float2 resolution, float dpr, float shapeWidth, float shapeHeight, float shapeRadius, float shapeRoundness) {
    float2 p2n = p2 + p / resolution.y;
    return roundedRectSDF(p2n, float2(0.0), shapeWidth / resolution.y,
                         shapeHeight / resolution.y, shapeRadius / resolution.y,
                         shapeRoundness, dpr);
}

float2 getNormal(float2 p2, float2 p, float2 resolution, float dpr, float shapeWidth, float shapeHeight, float shapeRadius, float shapeRoundness) {
    float eps = 0.7071 * 0.0005;
    float2 e1 = float2(1.0, 1.0);
    float2 e2 = float2(-1.0, 1.0);
    float2 e3 = float2(1.0, -1.0);
    float2 e4 = float2(-1.0, -1.0);
    
    return normalize(
        e1 * mainSDF(p2, p + eps * e1, resolution, dpr, shapeWidth, shapeHeight, shapeRadius, shapeRoundness) +
        e2 * mainSDF(p2, p + eps * e2, resolution, dpr, shapeWidth, shapeHeight, shapeRadius, shapeRoundness) +
        e3 * mainSDF(p2, p + eps * e3, resolution, dpr, shapeWidth, shapeHeight, shapeRadius, shapeRoundness) +
        e4 * mainSDF(p2, p + eps * e4, resolution, dpr, shapeWidth, shapeHeight, shapeRadius, shapeRoundness)
    );
}

float vec2ToAngle(float2 v) {
    const float PI = 3.14159265359;
    float angle = atan2(v.y, v.x);
    if (angle < 0.0) angle += 2.0 * PI;
    return angle;
}

vertex VertexOut vertex_main(VertexIn in [[stage_in]]) {
    VertexOut out;
    float2 uv = (in.position.xy + 1.0) * 0.5;
    out.uv = float2(uv.x, 1.0 - uv.y);
    out.position = float4(in.position, 0.0, 1.0);
    return out;
}

fragment float4 fragment_bg(VertexOut in [[stage_in]],
                           constant float2 &u_resolution [[buffer(0)]],
                           constant float &u_dpr [[buffer(1)]],
                           constant float2 &u_mouse [[buffer(2)]],
                           constant float2 &u_mouseSpring [[buffer(3)]],
                           constant float &u_shapeWidth [[buffer(4)]],
                           constant float &u_shapeHeight [[buffer(5)]],
                           constant float &u_shapeRadius [[buffer(6)]],
                           constant float &u_shapeRoundness [[buffer(7)]],
                           constant float &u_shadowExpand [[buffer(8)]],
                           constant float &u_shadowFactor [[buffer(9)]],
                           constant float2 &u_shadowPosition [[buffer(10)]],
                           constant int &u_bgType [[buffer(11)]],
                           constant float &u_bgTextureRatio [[buffer(12)]],
                           constant int &u_bgTextureReady [[buffer(13)]],
                           constant float2 &u_bgTextureScrollOffset [[buffer(14)]],
                           texture2d<float> u_bgTexture [[texture(0)]],
                           sampler u_bgTextureSampler [[sampler(0)]]) {
    
    float2 v_uv = in.uv;
    float2 gl_FragCoord = in.position.xy;
    
    float2 u_resolution1x = u_resolution.xy / u_dpr;
    float3 bgColor = float3(1.0);
    
    if (u_bgType <= 0) {
        bgColor = float3(1.0 - chessboard(gl_FragCoord / u_dpr, 20.0, 2) / 4.0);
    } else if (u_bgType <= 1) {
        if (v_uv.x < 0.5 && v_uv.y > 0.5) {
            bgColor = float3(chessboard(gl_FragCoord / u_dpr, 10.0, 0));
        } else if (v_uv.x > 0.5 && v_uv.y < 0.5) {
            bgColor = float3(chessboard(gl_FragCoord / u_dpr, 10.0, 1));
        } else if (v_uv.x < 0.5 && v_uv.y < 0.5) {
            bgColor = float3(0.0);
        }
    } else if (u_bgType <= 2) {
        bgColor = float3(halfColor(gl_FragCoord / u_resolution) * 0.6 + 0.3);
    } else if (u_bgType <= 11) {
        if (u_bgTextureReady != 1) {
            bgColor = float3(1.0 - chessboard(gl_FragCoord / u_dpr, 20.0, 2) / 4.0);
        } else {
            float2 uv = getCoverUV(v_uv, u_resolution.x / u_resolution.y, u_bgTextureRatio);
            float2 scrollUV = -u_bgTextureScrollOffset / u_resolution;
            uv += scrollUV;
            bgColor = u_bgTexture.sample(u_bgTextureSampler, uv).rgb;
        }
    }
    
    float2 p2 = (float2(0, 0) - u_mouseSpring +
                 float2(u_shadowPosition.x * u_dpr, u_shadowPosition.y * u_dpr)) / u_resolution.y;
    float merged = mainSDF(p2, gl_FragCoord, u_resolution, u_dpr, u_shapeWidth, u_shapeHeight, u_shapeRadius, u_shapeRoundness);
    
    float shadow = exp(-1.0 / u_shadowExpand * abs(merged) * u_resolution1x.y) * 0.6 * u_shadowFactor;
    
    return float4(bgColor - float3(shadow), 1.0);
}

fragment float4 fragment_bg_vblur(VertexOut in [[stage_in]],
                                  constant float2 &u_resolution [[buffer(0)]],
                                  constant int &u_blurRadius [[buffer(1)]],
                                  constant float *u_blurWeights [[buffer(2)]],
                                  texture2d<float> u_prevPassTexture [[texture(0)]],
                                  sampler u_prevPassTextureSampler [[sampler(0)]]) {
    float2 v_uv = in.uv;
    float2 texelSize = 1.0 / u_resolution;
    float4 color = u_prevPassTexture.sample(u_prevPassTextureSampler, v_uv) * u_blurWeights[0];
    
    for (int i = 1; i <= u_blurRadius; ++i) {
        float w = u_blurWeights[i];
        float2 offset = float2(float(i)) * texelSize;
        color += u_prevPassTexture.sample(u_prevPassTextureSampler, v_uv + float2(offset.x, 0.0)) * w;
        color += u_prevPassTexture.sample(u_prevPassTextureSampler, v_uv - float2(offset.x, 0.0)) * w;
    }
    
    return color;
}

fragment float4 fragment_bg_hblur(VertexOut in [[stage_in]],
                                   constant float2 &u_resolution [[buffer(0)]],
                                   constant int &u_blurRadius [[buffer(1)]],
                                   constant float *u_blurWeights [[buffer(2)]],
                                   texture2d<float> u_prevPassTexture [[texture(0)]],
                                   sampler u_prevPassTextureSampler [[sampler(0)]]) {
    float2 v_uv = in.uv;
    float2 texelSize = 1.0 / u_resolution;
    float4 color = u_prevPassTexture.sample(u_prevPassTextureSampler, v_uv) * u_blurWeights[0];
    
    for (int i = 1; i <= u_blurRadius; ++i) {
        float w = u_blurWeights[i];
        float2 offset = float2(float(i)) * texelSize;
        color += u_prevPassTexture.sample(u_prevPassTextureSampler, v_uv + float2(0.0, offset.y)) * w;
        color += u_prevPassTexture.sample(u_prevPassTextureSampler, v_uv - float2(0.0, offset.y)) * w;
    }
    
    return color;
}

fragment float4 fragment_main(VertexOut in [[stage_in]],
                             constant float2 &u_resolution [[buffer(0)]],
                             constant float &u_dpr [[buffer(1)]],
                             constant float2 &u_mouse [[buffer(2)]],
                             constant float2 &u_mouseSpring [[buffer(3)]],
                             constant float &u_shapeWidth [[buffer(4)]],
                             constant float &u_shapeHeight [[buffer(5)]],
                             constant float &u_shapeRadius [[buffer(6)]],
                             constant float &u_shapeRoundness [[buffer(7)]],
                             constant float4 &u_tint [[buffer(8)]],
                             constant float &u_refThickness [[buffer(9)]],
                             constant float &u_refFactor [[buffer(10)]],
                             constant float &u_refDispersion [[buffer(11)]],
                             constant float &u_refFresnelRange [[buffer(12)]],
                             constant float &u_refFresnelFactor [[buffer(13)]],
                             constant float &u_refFresnelHardness [[buffer(14)]],
                             constant float &u_glareRange [[buffer(15)]],
                             constant float &u_glareConvergence [[buffer(16)]],
                             constant float &u_glareOppositeFactor [[buffer(17)]],
                             constant float &u_glareFactor [[buffer(18)]],
                             constant float &u_glareHardness [[buffer(19)]],
                             constant float &u_glareAngle [[buffer(20)]],
                             constant int &u_blurEdge [[buffer(21)]],
                             constant int &STEP [[buffer(22)]],
                             texture2d<float> u_blurredBg [[texture(0)]],
                             texture2d<float> u_bg [[texture(1)]],
                             sampler u_blurredBgSampler [[sampler(0)]],
                             sampler u_bgSampler [[sampler(1)]]) {
    
    const float PI = 3.14159265359;
    const float N_R = 1.0 - 0.02;
    const float N_G = 1.0;
    const float N_B = 1.0 + 0.02;
    
    float2 v_uv = in.uv;
    float2 gl_FragCoord = in.position.xy;
    
    float2 u_resolution1x = u_resolution.xy / u_dpr;
    float2 p2 = (float2(0, 0) - u_mouseSpring) / u_resolution.y;
    float merged = mainSDF(p2, gl_FragCoord, u_resolution, u_dpr, u_shapeWidth, u_shapeHeight, u_shapeRadius, u_shapeRoundness);
    
    float4 outColor;
    
    if (merged < 0.005) {
        float nmerged = -1.0 * (merged * u_resolution1x.y);
        
        float x_R_ratio = 1.0 - nmerged / u_refThickness;
        float thetaI = asin(pow(x_R_ratio, 2.0));
        float thetaT = asin(1.0 / u_refFactor * sin(thetaI));
        float edgeFactor = -1.0 * tan(thetaT - thetaI);
        if (nmerged >= u_refThickness) {
            edgeFactor = 0.0;
        }
        
        if (edgeFactor <= 0.0) {
            outColor = u_blurredBg.sample(u_blurredBgSampler, v_uv);
            outColor = mix(outColor, float4(u_tint.rgb, 1.0), u_tint.a * 0.8);
        } else {
            float edgeH = nmerged / u_refThickness;
            float2 normal = getNormal(p2, gl_FragCoord, u_resolution, u_dpr, u_shapeWidth, u_shapeHeight, u_shapeRadius, u_shapeRoundness);
            
            float2 offset = -normal * edgeFactor * 0.05 * u_dpr *
                float2(u_resolution.y / (u_resolution1x.x * u_dpr), 1.0);
            
            float bgR = u_bg.sample(u_bgSampler, v_uv + offset * (1.0 - (N_R - 1.0) * u_refDispersion)).r;
            float bgG = u_bg.sample(u_bgSampler, v_uv + offset * (1.0 - (N_G - 1.0) * u_refDispersion)).g;
            float bgB = u_bg.sample(u_bgSampler, v_uv + offset * (1.0 - (N_B - 1.0) * u_refDispersion)).b;
            
            float blurR = u_blurredBg.sample(u_blurredBgSampler, v_uv + offset * (1.0 - (N_R - 1.0) * u_refDispersion)).r;
            float blurG = u_blurredBg.sample(u_blurredBgSampler, v_uv + offset * (1.0 - (N_G - 1.0) * u_refDispersion)).g;
            float blurB = u_blurredBg.sample(u_blurredBgSampler, v_uv + offset * (1.0 - (N_B - 1.0) * u_refDispersion)).b;
            
            float mixRate = u_blurEdge > 0 ? 1.0 : edgeH;
            float4 blurredPixel = float4(
                mix(bgR, blurR, mixRate),
                mix(bgG, blurG, mixRate),
                mix(bgB, blurB, mixRate),
                1.0
            );
            
            outColor = mix(blurredPixel, float4(u_tint.rgb, 1.0), u_tint.a * 0.8);
            
            float fresnelFactor = clamp(
                pow(1.0 + merged * u_resolution1x.y / 1500.0 * pow(500.0 / u_refFresnelRange, 2.0) + u_refFresnelHardness, 5.0),
                0.0, 1.0
            );
            
            outColor = mix(outColor, float4(1.0), fresnelFactor * u_refFresnelFactor * 0.7 * length(normal));
            
            float glareGeoFactor = clamp(
                pow(1.0 + merged * u_resolution1x.y / 1500.0 * pow(500.0 / u_glareRange, 2.0) + u_glareHardness, 5.0),
                0.0, 1.0
            );
            
            float glareAngle = (vec2ToAngle(normalize(normal)) - PI / 4.0 + u_glareAngle) * 2.0;
            int glareFarside = 0;
            if ((glareAngle > PI * (2.0 - 0.5) && glareAngle < PI * (4.0 - 0.5)) || glareAngle < PI * (0.0 - 0.5)) {
                glareFarside = 1;
            }
            
            float glareAngleFactor = (0.5 + sin(glareAngle) * 0.5) *
                (glareFarside == 1 ? 1.2 * u_glareOppositeFactor : 1.2) * u_glareFactor;
            glareAngleFactor = clamp(pow(glareAngleFactor, 0.1 + u_glareConvergence * 2.0), 0.0, 1.0);
            
            outColor = mix(outColor, float4(1.0), glareAngleFactor * glareGeoFactor * length(normal));
        }
    } else {
        outColor = u_bg.sample(u_bgSampler, v_uv);
    }
    
    outColor = mix(outColor, u_bg.sample(u_bgSampler, v_uv), smoothstep(-0.001, 0.001, merged));
    
    return outColor;
}
