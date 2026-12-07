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
	MainCode PixelShaderUp
	[[
		float4 main( VS_OUTPUT v ) : PDX_COLOR
		{
			float2 uv = v.vTexCoord;
			float4 OutColor = tex2D( MapTexture, uv );
			float a = OutColor.a;

			// Dual-band slow champagne gold sheen
			float cycle1 = frac( Time * 0.28f ) * 2.4f - 0.7f;
			float cycle2 = frac( Time * 0.28f + 0.14f ) * 2.4f - 0.7f;
			float diag = uv.x + uv.y * 0.24f;
			float sd1 = ( diag - cycle1 ) * 7.5f;
			float sd2 = ( diag - cycle2 ) * 13.0f;
			float sweep1 = exp( -( sd1 * sd1 ) ) * 0.21f;
			float sweep2 = exp( -( sd2 * sd2 ) ) * 0.10f;

			float edgeY = min( uv.y, 1.0f - uv.y );
			float edgeX = min( uv.x, 1.0f - uv.x );
			float rim = max( 1.0f - smoothstep( 0.0f, 0.14f, edgeY ), 1.0f - smoothstep( 0.0f, 0.035f, edgeX ) );
			float breath = 0.50f + 0.50f * sin( Time * 2.2f );

			float3 sheen = float3( 1.0f, 0.94f, 0.74f ) * ( sweep1 + sweep2 )
				+ float3( 0.22f, 0.17f, 0.06f ) * rim * ( 0.35f + 0.45f * breath );
			OutColor.rgb += sheen * a;
			OutColor *= Color;
			return OutColor;
		}
	]]

	MainCode PixelShaderOver
	[[
		float4 main( VS_OUTPUT v ) : PDX_COLOR
		{
			float2 uv = v.vTexCoord;
			float4 OutColor = tex2D( MapTexture, uv );
			float a = OutColor.a;
			float topHi = 1.0f - smoothstep( 0.0f, 0.38f, uv.y );
			float cycle = frac( Time * 0.48f ) * 2.2f - 0.6f;
			float sd = ( uv.x + uv.y * 0.24f - cycle ) * 7.0f;
			float sweep = exp( -( sd * sd ) ) * 0.24f;
			OutColor.rgb += ( float3( 0.09f, 0.075f, 0.045f ) + float3( 0.10f, 0.085f, 0.05f ) * topHi + float3( 1.0f, 0.95f, 0.78f ) * sweep ) * a;
			OutColor *= Color;
			return OutColor;
		}
	]]

	MainCode PixelShaderDown
	[[
		float4 main( VS_OUTPUT v ) : PDX_COLOR
		{
			float2 uv = v.vTexCoord;
			float4 OutColor = tex2D( MapTexture, uv );
			float topInset = 1.0f - smoothstep( 0.0f, 0.30f, uv.y );
			OutColor.rgb *= float3( 0.87f, 0.84f, 0.80f ) * ( 1.0f - topInset * 0.18f );
			OutColor *= Color;
			return OutColor;
		}
	]]

	MainCode PixelShaderDisable
	[[
		float4 main( VS_OUTPUT v ) : PDX_COLOR
		{
			float4 OutColor = tex2D( MapTexture, v.vTexCoord );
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

Effect Up      { VertexShader = "VertexShader" PixelShader = "PixelShaderUp"      BlendState = "BlendState" }
Effect Down    { VertexShader = "VertexShader" PixelShader = "PixelShaderDown"    BlendState = "BlendState" }
Effect Disable { VertexShader = "VertexShader" PixelShader = "PixelShaderDisable" BlendState = "BlendState" }
Effect Over    { VertexShader = "VertexShader" PixelShader = "PixelShaderOver"    BlendState = "BlendState" }
