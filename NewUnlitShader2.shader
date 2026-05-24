Shader "Custom/FakeSpecular16_Scratched_Final"
{
    Properties
    {
        _BaseMap ("Base Color", 2D) = "white" {}
        _BaseColor ("Color Tint", Color) = (1,1,1,1)

        _NormalMap ("Normal Map", 2D) = "bump" {}
        _NormalTiling ("Normal Map Tiling", Float) = 1

        _ScratchTex ("Scratch Texture", 2D) = "gray" {}
        _ScratchStrength ("Scratch Strength", Range(0,1)) = 0.08
        _ScratchTiling ("Scratch Tiling", Float) = 4

        _SpecColor ("Specular Color", Color) = (1,1,1,1)
        _SpecPower ("Specular Power", Float) = 64
        _Brightness ("Texture Brightness", Float) = 1
        _ShadowSpecularControl ("Shadow Specular Reduction", Float) = 0.7
        _FakeSpecRadius ("Highlight Radius", Float) = 6

        _FakeSpecCamFadeStart ("Camera Fade Start", Float) = 10
        _FakeSpecCamFadeEnd ("Camera Fade End", Float) = 30

        _Light0 ("Light0", Vector) = (0,0,0,0)
        _Light1 ("Light1", Vector) = (0,0,0,0)
        _Light2 ("Light2", Vector) = (0,0,0,0)
        _Light3 ("Light3", Vector) = (0,0,0,0)
    }

    SubShader
    {
        Tags
        {
            "RenderPipeline"="UniversalPipeline"
            "RenderType"="Opaque"
        }

        Pass
        {
            HLSLPROGRAM

            #pragma vertex vert
            #pragma fragment frag
            #pragma multi_compile _ LIGHTMAP_ON

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

            struct Attributes
            {
                float4 positionOS : POSITION;
                float3 normalOS : NORMAL;
                float4 tangentOS : TANGENT;
                float2 uv : TEXCOORD0;
                float2 uvLM : TEXCOORD1;
            };

            struct Varyings
            {
                float4 positionHCS : SV_POSITION;

                float2 uv : TEXCOORD0;

                DECLARE_LIGHTMAP_OR_SH(lightmapUV, vertexSH, 1);

                float3 worldPos : TEXCOORD2;
                float3 normalWS : TEXCOORD3;
                float3 tangentWS : TEXCOORD4;
                float3 bitangentWS : TEXCOORD5;
                float3 viewDirWS : TEXCOORD6;

                float camFade : TEXCOORD7;
            };

            TEXTURE2D(_BaseMap);
            SAMPLER(sampler_BaseMap);

            TEXTURE2D(_NormalMap);
            SAMPLER(sampler_NormalMap);

            TEXTURE2D(_ScratchTex);
            SAMPLER(sampler_ScratchTex);

            CBUFFER_START(UnityPerMaterial)

                float4 _BaseMap_ST;
                float4 _BaseColor;
                float4 _SpecColor;

                float _SpecPower;
                float _Brightness;
                float _ShadowSpecularControl;
                float _FakeSpecRadius;

                float _FakeSpecCamFadeStart;
                float _FakeSpecCamFadeEnd;

                float _ScratchStrength;
                float _ScratchTiling;

                float _NormalTiling;

                float4 _Light0,_Light1,_Light2,_Light3;

            CBUFFER_END

            Varyings vert(Attributes v)
            {
                Varyings o;

                o.positionHCS =
                    TransformObjectToHClip(v.positionOS.xyz);

                o.uv =
                    TRANSFORM_TEX(v.uv, _BaseMap);

                o.worldPos =
                    TransformObjectToWorld(v.positionOS.xyz);

                float3 nWS =
                    TransformObjectToWorldNormal(v.normalOS);

                o.normalWS = nWS;

                o.tangentWS =
                    normalize(
                        TransformObjectToWorldDir(v.tangentOS.xyz)
                    );

                o.bitangentWS =
                    cross(nWS, o.tangentWS) * v.tangentOS.w;

                o.viewDirWS =
                    GetWorldSpaceViewDir(o.worldPos);

                float camDist =
                    distance(_WorldSpaceCameraPos, o.worldPos);

                o.camFade =
                    saturate(
                        (_FakeSpecCamFadeEnd - camDist) /
                        (_FakeSpecCamFadeEnd - _FakeSpecCamFadeStart)
                    );

                OUTPUT_LIGHTMAP_UV(
                    v.uvLM,
                    unity_LightmapST,
                    o.lightmapUV
                );

                OUTPUT_SH(nWS, o.vertexSH);

                return o;
            }

            float4 frag(Varyings i) : SV_Target
            {
                if (i.camFade <= 0.0)
                    discard;

                // BASE TEXTURE

                half4 tex =
                    SAMPLE_TEXTURE2D(
                        _BaseMap,
                        sampler_BaseMap,
                        i.uv
                    );

                // SCRATCHES

                float2 scratchUV =
                    i.uv * _ScratchTiling;

                half scratch =
                    SAMPLE_TEXTURE2D(
                        _ScratchTex,
                        sampler_ScratchTex,
                        scratchUV
                    ).r;

                scratch =
                    (scratch - 0.5) * 2.0;

                scratch =
                    sign(scratch) *
                    pow(abs(scratch), 1.5);

                // BAKED GI

                half3 bakedGI = 1;

                #ifdef LIGHTMAP_ON

                    bakedGI =
                        SAMPLE_GI(
                            i.lightmapUV,
                            i.vertexSH,
                            i.normalWS
                        );

                #endif

                // NORMAL MAP WITH SEPARATE TILING

                float2 normalUV =
                    i.uv / _BaseMap_ST.xy * _NormalTiling;

                half3x3 TBN =
                    half3x3(
                        i.tangentWS,
                        i.bitangentWS,
                        i.normalWS
                    );

                half3 normalWS =
                    normalize(
                        mul(
                            UnpackNormal(
                                SAMPLE_TEXTURE2D(
                                    _NormalMap,
                                    sampler_NormalMap,
                                    normalUV
                                )
                            ),
                            TBN
                        )
                    );

                half3 viewDir =
                    normalize(i.viewDirWS);

                // LIGHTS

                float4 lights[4] =
                {
                    _Light0,_Light1,_Light2,_Light3,
                };

                half radiusSq =
                    _FakeSpecRadius * _FakeSpecRadius;

                half3 combinedDir = 0;
                half combinedWeight = 0;

                for (int li = 0; li < 4; li++)
                {
                    float4 L = lights[li];

                    if (L.w <= 0)
                        continue;

                    float3 L_dir =
                        L.xyz - i.worldPos;

                    float dSq =
                        dot(L_dir, L_dir);

                    if (dSq > radiusSq)
                        continue;

                    float invDist =
                        rsqrt(dSq + 1e-5);

                    L_dir *= invDist;

                    float NdotL =
                        dot(normalWS, L_dir);

                    if (NdotL <= 0)
                        continue;

                    float falloff =
                        saturate(1.0 - dSq / radiusSq);

                    falloff *= falloff;

                    float weight =
                        falloff * L.w * NdotL;

                    combinedDir +=
                        L_dir * weight;

                    combinedWeight +=
                        weight;
                }

                // SPECULAR

                half3 highlight = 0;

                if (combinedWeight > 0.001)
                {
                    combinedDir =
                        normalize(combinedDir);

                    half3 H =
                        normalize(combinedDir + viewDir);

                    half spec =
                        pow(
                            saturate(dot(normalWS, H)),
                            max(_SpecPower, 0.1)
                        );

                    highlight =
                        _SpecColor.rgb *
                        spec *
                        combinedWeight;
                }

                highlight *=
                    i.camFade *
                    lerp(
                        1.0,
                        length(bakedGI),
                        _ShadowSpecularControl
                    );

                // FINAL COLOR

                half3 finalColor =
                    tex.rgb *
                    _BaseColor.rgb *
                    _Brightness *
                    bakedGI
                    + highlight;

                // LIGHT-REACTIVE SCRATCHES

                finalColor +=
                    scratch *
                    _ScratchStrength *
                    saturate(length(bakedGI));

                return half4(
                    finalColor,
                    tex.a * _BaseColor.a
                );
            }

            ENDHLSL
        }
    }
}