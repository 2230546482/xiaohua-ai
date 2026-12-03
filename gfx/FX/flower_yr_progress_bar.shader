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
			// Runs smoothly from 0.0 -> 1.0 across animation_rate_fps duration (15.0s for 2 frames @ 0.0667 fps),
			// then locks at 1.0 during pause_on_loop = 3600!
			float progress = saturate( ( Offset.x + AnimationTime / NO_OF_FRAMES ) * ( NO_OF_FRAMES / ( NO_OF_FRAMES - 1.0f ) ) );
			Out.vPosition = mul( WorldViewProjectionMatrix, float4( v.vPosition.xyz, 1.0f ) );
			Out.vTexCoord = v.vTexCoord + Offset;
			Out.vAnimData = float4( v.vTexCoord.x * NO_OF_FRAMES, v.vTexCoord.y, progress, Offset.x );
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
			float u = saturate( v.vAnimData.x );
			float y = saturate( v.vAnimData.y );
			float prog = v.vAnimData.z;

			// Dark metallic groove background
			float3 trackCol = float3( 0.11f, 0.09f, 0.06f );
			float borderY = smoothstep( 0.0f, 0.22f, y ) * smoothstep( 1.0f, 0.78f, y );

			// Filled molten gold beam
			float fillMask = 1.0f - smoothstep( prog - 0.008f, prog + 0.004f, u );
			float tipGlow = exp( -pow( ( u - prog ) * 36.0f, 2.0f ) ) * step( 0.01f, prog ) * ( 1.0f - step( 0.995f, prog ) * 0.5f );
			float shimmer = 0.85f + 0.15f * sin( u * 26.0f - Time * 7.5f );
			float donePulse = step( 0.985f, prog ) * ( 0.16f + 0.16f * sin( Time * 6.0f ) );

			float3 goldBar = lerp( float3( 0.92f, 0.56f, 0.08f ), float3( 1.00f, 0.88f, 0.28f ), u ) * shimmer + donePulse;
			float3 sparkCol = float3( 1.00f, 0.98f, 0.80f ) * tipGlow * 1.4f;

			float3 col = lerp( trackCol, goldBar, fillMask ) * ( 0.72f + 0.28f * borderY ) + sparkCol;
			return float4( saturate( col ), 0.96f ) * Color;
		}
	]]
}

BlendState BlendState
{
	BlendEnable = yes
	SourceBlend = "SRC_ALPHA"
	DestBlend = "INV_SRC_ALPHA"
}

Effect Up      { VertexShader = "VertexShader"  PixelShader = "PixelShader"  BlendState = "BlendState" }
Effect Down    { VertexShader = "VertexShader"  PixelShader = "PixelShader"  BlendState = "BlendState" }
Effect Disable { VertexShader = "VertexShader"  PixelShader = "PixelShader"  BlendState = "BlendState" }
Effect Over    { VertexShader = "VertexShader"  PixelShader = "PixelShader"  BlendState = "BlendState" }
