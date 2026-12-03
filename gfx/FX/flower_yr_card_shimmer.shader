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
			Out.vTexCoord = v.vTexCoord;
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
			float2 uv = v.vTexCoord;
			float4 baseTex = tex2D( MapTexture, uv );
			if ( baseTex.a < 0.02f )
			{
				return float4( 0.0f, 0.0f, 0.0f, 0.0f );
			}

			// Periodic SSR holographic gold sweep across the UI frame / card
			float cycle = fmod( Time * 0.42f, 2.4f );
			float diag = uv.x * 0.78f + uv.y * 0.42f;
			float band = exp( -pow( ( diag - ( cycle - 0.35f ) ) * 14.0f, 2.0f ) );

			// Subtle golden rim breathing along outer border
			float edge = max(
				max( 1.0f - smoothstep( 0.0f, 0.045f, uv.x ), smoothstep( 0.955f, 1.0f, uv.x ) ),
				max( 1.0f - smoothstep( 0.0f, 0.035f, uv.y ), smoothstep( 0.965f, 1.0f, uv.y ) )
			);
			float rimPulse = ( 0.14f + 0.12f * sin( Time * 2.8f ) ) * edge;

			float3 sheen = float3( 1.00f, 0.88f, 0.38f ) * ( band * 0.24f + rimPulse );
			float3 finalCol = saturate( baseTex.rgb + sheen );
			return float4( finalCol, baseTex.a ) * Color;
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
