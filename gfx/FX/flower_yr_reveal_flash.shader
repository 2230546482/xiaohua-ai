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
	MainCode PixelShader
	[[
		float4 main( VS_OUTPUT v ) : PDX_COLOR
		{
			float t = v.vAnimData.z;
			if ( t >= 0.96f )
			{
				return float4( 0.0f, 0.0f, 0.0f, 0.0f );
			}

			float2 localUV = v.vAnimData.xy;
			float2 c = ( localUV - 0.5f ) * 2.0f;
			float r = length( float2( c.x * 1.15f, c.y ) );

			// Expanding golden shockwave ring + center flash burst
			float flash = exp( -t * 4.2f ) * ( 1.0f - smoothstep( 0.0f, 1.35f, r ) * 0.45f );
			float ringPos = t * 1.45f;
			float ring = exp( -pow( ( r - ringPos ) * 9.5f, 2.0f ) ) * ( 1.0f - t );

			// Subtle golden sunburst rays
			float ang = atan2( c.y, c.x );
			float rays = pow( 0.5f + 0.5f * cos( ang * 12.0f + t * 2.4f ), 3.0f ) * exp( -t * 3.0f ) * ( 1.0f - smoothstep( 0.1f, 1.3f, r ) );

			float intensity = saturate( flash * 0.92f + ring * 0.85f + rays * 0.45f );
			float tailFade = 1.0f - smoothstep( 0.78f, 0.95f, t );

			float3 goldCore = lerp( float3( 1.00f, 0.72f, 0.12f ), float3( 1.00f, 0.97f, 0.78f ), saturate( flash + ring * 0.6f ) );
			return float4( goldCore, intensity * tailFade ) * Color;
		}
	]]
}

BlendState BlendState
{
	BlendEnable = yes
	SourceBlend = "SRC_ALPHA"
	DestBlend = "ONE"
}

Effect Up      { VertexShader = "VertexShader"  PixelShader = "PixelShader"  BlendState = "BlendState" }
Effect Down    { VertexShader = "VertexShader"  PixelShader = "PixelShader"  BlendState = "BlendState" }
Effect Disable { VertexShader = "VertexShader"  PixelShader = "PixelShader"  BlendState = "BlendState" }
Effect Over    { VertexShader = "VertexShader"  PixelShader = "PixelShader"  BlendState = "BlendState" }
