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
			AddressU = "Clamp"
			AddressV = "Clamp"
		}
	}
}

VertexStruct VS_OUTPUT
{
	float4 vPosition : PDX_POSITION;
	float2 vTexCoord : TEXCOORD0;
};

VertexShader =
{
	MainCode VertexShader
	[[
		VS_OUTPUT main( const VS_INPUT v )
		{
			VS_OUTPUT Out;
			Out.vPosition = mul( WorldViewProjectionMatrix, float4( v.vPosition.xyz, 1.0f ) );
			Out.vTexCoord = v.vTexCoord + Offset;
			return Out;
		}
	]]
}

PixelShader =
{
	MainCode PixelShaderFrostIdle
	[[
		float4 main( VS_OUTPUT v ) : PDX_COLOR
		{
			float2 uv = v.vTexCoord;
			float4 OutColor = tex2D( MapTexture, uv );
			float a = OutColor.a;

			//双带慢速冰晶折射扫光
			float cycle1 = frac( Time * 0.31f ) * 2.5f - 0.75f;
			float cycle2 = frac( Time * 0.31f + 0.11f ) * 2.5f - 0.75f;
			float diag = uv.x * 0.76f + uv.y * 0.54f;
			float sd1 = ( diag - cycle1 ) * 8.5f;
			float sd2 = ( diag - cycle2 ) * 16.0f;
			float sweep = exp( -( sd1 * sd1 ) ) * 0.34f + exp( -( sd2 * sd2 ) ) * 0.20f;

			//边缘寒光呼吸
			float edgeX = min( uv.x, 1.0f - uv.x );
			float edgeY = min( uv.y, 1.0f - uv.y );
			float rim = max( 1.0f - smoothstep( 0.0f, 0.09f, edgeX ), 1.0f - smoothstep( 0.0f, 0.07f, edgeY ) );
			float pulse = 0.45f + 0.55f * sin( Time * 2.1f );

			//冰晶高光微闪
			float lum = dot( OutColor.rgb, float3( 0.299f, 0.587f, 0.114f ) );
			float glintMask = smoothstep( 0.78f, 0.96f, lum ) * rim;
			float glintWave = pow( 0.5f + 0.5f * sin( Time * 3.7f + uv.x * 11.3f - uv.y * 7.9f ), 4.0f );

			float3 frostGlow = float3( 0.84f, 0.96f, 1.00f ) * sweep * smoothstep( 0.08f, 0.45f, a )
				+ float3( 0.16f, 0.48f, 0.78f ) * rim * smoothstep( 0.10f, 0.42f, a ) * ( 0.16f + 0.22f * pulse )
				+ float3( 0.92f, 0.99f, 1.00f ) * glintMask * glintWave * 0.30f;

			OutColor.rgb = saturate( OutColor.rgb + frostGlow );
			OutColor *= Color;
			return OutColor;
		}
	]]
}

BlendState BlendState
{
	BlendEnable = yes
	AlphaTest = no
	SourceBlend = "src_alpha"
	DestBlend = "inv_src_alpha"
}

Effect Up      { VertexShader = "VertexShader" PixelShader = "PixelShaderFrostIdle" BlendState = "BlendState" }
Effect Down    { VertexShader = "VertexShader" PixelShader = "PixelShaderFrostIdle" BlendState = "BlendState" }
Effect Disable { VertexShader = "VertexShader" PixelShader = "PixelShaderFrostIdle" BlendState = "BlendState" }
Effect Over    { VertexShader = "VertexShader" PixelShader = "PixelShaderFrostIdle" BlendState = "BlendState" }
