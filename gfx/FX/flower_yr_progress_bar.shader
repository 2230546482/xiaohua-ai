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

			float3 trackCol = float3( 0.08f, 0.07f, 0.055f );
			float bevelY = smoothstep( 0.0f, 0.25f, y ) * ( 1.0f - smoothstep( 0.75f, 1.0f, y ) );

			float fillMask = 1.0f - smoothstep( prog - 0.005f, prog + 0.003f, u );
			float edgeSpark = exp( -pow( ( u - prog ) * 55.0f, 2.0f ) ) * step( 0.01f, prog ) * ( 1.0f - step( 0.992f, prog ) * 0.55f );

			float3 brassBar = lerp( float3( 0.72f, 0.50f, 0.16f ), float3( 0.98f, 0.80f, 0.28f ), u );
			float3 tipTint = float3( 1.00f, 0.96f, 0.78f ) * edgeSpark * 0.75f;

			float3 col = lerp( trackCol, brassBar, fillMask ) * ( 0.78f + 0.22f * bevelY ) + tipTint;
			return float4( saturate( col ), 0.98f ) * Color;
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
