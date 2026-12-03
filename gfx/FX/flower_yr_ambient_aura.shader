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
			float2 d = ( uv - 0.5f ) * 2.0f;
			float dist = length( float2( d.x * 0.92f, d.y * 1.05f ) );
			float outer = smoothstep( 0.55f, 1.18f, dist );

			float2 uv1 = uv * float2( 2.4f, 1.4f ) + float2( Time * 0.025f, -Time * 0.018f );
			float2 uv2 = uv * float2( 4.1f, 2.8f ) + float2( -Time * 0.019f, Time * 0.022f );
			float n1 = tex2D( MapTexture, uv1 ).r;
			float n2 = tex2D( MapTexture, uv2 ).g;
			float energy = 0.55f * n1 + 0.45f * n2;

			// Diagonal golden rays sweeping softly in the dark arena
			float ray = 0.5f + 0.5f * sin( ( d.x * 3.8f + d.y * 2.1f ) - Time * 1.15f );
			float pulse = 0.80f + 0.20f * sin( Time * 2.1f );
			float sparks = smoothstep( 0.78f, 0.96f, n1 * 0.5f + n2 * 0.5f ) * ( 0.4f + 0.6f * ray );

			float3 obsidian = float3( 0.03f, 0.022f, 0.012f );
			float3 amberGlow = float3( 1.00f, 0.74f, 0.14f ) * ( 0.18f + 0.34f * energy ) * pulse;
			float3 hotSpark = float3( 1.00f, 0.92f, 0.46f ) * sparks * 0.55f;

			float3 col = saturate( obsidian + amberGlow * outer + hotSpark * outer );
			float alpha = saturate( outer * ( 0.42f + 0.36f * energy ) * pulse );

			return float4( col, alpha ) * Color;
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
