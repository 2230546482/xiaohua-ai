Includes = {
	"buttonstate.fxh"
}

PixelShader =
{
	Samplers =
	{
		MapTexture =
		{
			Index = 0
			MagFilter = "Linear"
			MinFilter = "Linear"
			MipFilter = "None"
			AddressU = "Wrap"
			AddressV = "Wrap"
		}
	}
}

VertexStruct VS_OUTPUT
{
	float4 vPosition : PDX_POSITION;
	float2 vTexCoord : TEXCOORD0;
	float4 vAnimData : TEXCOORD1;
};

VertexShader =
{
	MainCode VertexShader
	[[
		static const float NO_OF_FRAMES = 2.0f;

		VS_OUTPUT main( const VS_INPUT v )
		{
			VS_OUTPUT Out;
			float t = saturate( ( Offset.x + AnimationTime / NO_OF_FRAMES ) * ( NO_OF_FRAMES / ( NO_OF_FRAMES - 1.0f ) ) );
			Out.vPosition = mul( WorldViewProjectionMatrix, float4( v.vPosition.xyz, 1.0f ) );
			Out.vTexCoord = v.vTexCoord + Offset;
			Out.vAnimData = float4( v.vTexCoord.x * NO_OF_FRAMES, v.vTexCoord.y, t, Offset.x );
			return Out;
		}
	]]
}

PixelShader =
{
	MainCode PixelShaderFrostBurst
	[[
		float4 main( VS_OUTPUT v ) : PDX_COLOR
		{
			float t = v.vAnimData.z;
			if ( t >= 0.94f )
			{
				return float4( 0.0f, 0.0f, 0.0f, 0.0f );
			}

			float2 uv = saturate( v.vAnimData.xy );

			//全宽有机羽化防矩形硬边
			float edgeX = min( uv.x, 1.0f - uv.x );
			float edgeY = min( uv.y, 1.0f - uv.y );
			float edgeFade = smoothstep( 0.0f, 0.065f, edgeX ) * smoothstep( 0.0f, 0.050f, edgeY );

			//三通道霜纹噪声
			float nLow  = tex2D( MapTexture, uv * 1.15f + float2( 0.13f, -0.09f ) ).r;
			float nMid  = tex2D( MapTexture, uv * 2.10f + float2( -0.21f, 0.17f ) ).g;
			float nHigh = tex2D( MapTexture, uv * 3.40f + float2( 0.07f, 0.29f ) ).b;
			float frostTex = saturate( nLow * 0.45f + nMid * 0.35f + nHigh * 0.20f );

			//中心急冻冲击波
			float2 d = ( uv - float2( 0.5f, 0.5f ) ) * float2( 1.0f, 1.408f );
			float r = length( d );
			float waveFront = t * 2.45f + ( frostTex - 0.5f ) * 0.22f;
			float ring = exp( -pow( ( r - waveFront ) * 9.5f, 2.0f ) );
			float ringEnv = ( 1.0f - smoothstep( 0.24f, 0.62f, t ) ) * smoothstep( 0.0f, 0.05f, t );

			//四框凝结闪光
			float borderBand = max( 1.0f - smoothstep( 0.01f, 0.09f, edgeX ), 1.0f - smoothstep( 0.01f, 0.07f, edgeY ) );
			float flashT = exp( -pow( ( t - 0.24f ) * 8.0f, 2.0f ) );
			float borderFlash = borderBand * flashT * ( 0.36f + 0.32f * nMid );

			//余韵寒雾消散
			float tailEnv = smoothstep( 0.02f, 0.14f, t ) * ( 1.0f - smoothstep( 0.30f, 0.90f, t ) );
			float mist = borderBand * ( 0.35f + 0.65f * frostTex ) * tailEnv * 0.38f;

			//微晶星点
			float spark = smoothstep( 0.80f, 0.97f, nHigh ) * tailEnv * ( 0.25f + 0.65f * borderBand );

			float3 iceCyan  = float3( 0.22f, 0.72f, 0.98f );
			float3 iceWhite = float3( 0.82f, 0.95f, 1.00f );
			float3 outRGB = iceCyan * ( ring * ringEnv * 0.58f + mist * 0.45f )
				+ iceWhite * ( ring * ringEnv * 0.22f + borderFlash * 0.56f + spark * 0.65f );
			float outA = saturate( ( ring * ringEnv * 0.34f + borderFlash * 0.44f + mist * 0.30f + spark * 0.55f ) * edgeFade ) * Color.a;

			return float4( outRGB * Color.rgb, outA );
		}
	]]
}

BlendState BlendState
{
	BlendEnable = yes
	AlphaTest = no
	SourceBlend = "src_alpha"
	DestBlend = "one"
}

Effect Up      { VertexShader = "VertexShader" PixelShader = "PixelShaderFrostBurst" BlendState = "BlendState" }
Effect Down    { VertexShader = "VertexShader" PixelShader = "PixelShaderFrostBurst" BlendState = "BlendState" }
Effect Disable { VertexShader = "VertexShader" PixelShader = "PixelShaderFrostBurst" BlendState = "BlendState" }
Effect Over    { VertexShader = "VertexShader" PixelShader = "PixelShaderFrostBurst" BlendState = "BlendState" }
