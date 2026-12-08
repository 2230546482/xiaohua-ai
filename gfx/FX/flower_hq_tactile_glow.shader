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
			// Lock quad vertices so overlay instantTextBoxType glyphs never drift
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

			// Ready-to-upgrade gentle breathing golden rim
			float edgeX = min( uv.x, 1.0f - uv.x );
			float edgeY = min( uv.y, 1.0f - uv.y );
			float rim = max( 1.0f - smoothstep( 0.0f, 0.085f, edgeX ), 1.0f - smoothstep( 0.0f, 0.19f, edgeY ) );
			float pulse = 0.45f + 0.55f * sin( Time * 3.1f );

			// Periodic diagonal champagne sweep (~2.8s cycle)
			float cycle = frac( Time * 0.36f ) * 2.6f - 0.8f;
			float diag = uv.x + uv.y * 0.32f;
			float sd = ( diag - cycle ) * 8.5f;
			float sweep = exp( -( sd * sd ) ) * 0.16f;

			float3 goldGlow = float3( 0.24f, 0.18f, 0.06f ) * rim * ( 0.28f + 0.48f * pulse )
				+ float3( 1.0f, 0.93f, 0.72f ) * sweep;
			OutColor.rgb += goldGlow * a;
			OutColor *= Color;
			return OutColor;
		}
	]]

	MainCode PixelShaderOver
	[[
		float4 main( VS_OUTPUT v ) : PDX_COLOR
		{
			float2 uv = v.vTexCoord;
			// Subtle inner lift inside texture without drifting text label
			float2 sampleUv = float2( uv.x, clamp( uv.y + 0.015f, 0.0f, 1.0f ) );
			float4 OutColor = tex2D( MapTexture, sampleUv );
			float a = OutColor.a;

			float edgeX = min( uv.x, 1.0f - uv.x );
			float edgeY = min( uv.y, 1.0f - uv.y );
			float rim = max( 1.0f - smoothstep( 0.0f, 0.075f, edgeX ), 1.0f - smoothstep( 0.0f, 0.17f, edgeY ) );
			float topHi = 1.0f - smoothstep( 0.0f, 0.36f, uv.y );
			float shimmer = 0.55f + 0.45f * sin( Time * 4.2f + ( uv.x + uv.y ) * 4.5f );

			float cycle = frac( Time * 0.62f ) * 2.2f - 0.6f;
			float diag = uv.x + uv.y * 0.32f;
			float sd = ( diag - cycle ) * 7.5f;
			float sweep = exp( -( sd * sd ) ) * 0.24f;

			float3 hoverTint = float3( 0.11f, 0.09f, 0.055f ) * shimmer
				+ float3( 0.14f, 0.12f, 0.08f ) * topHi
				+ float3( 0.28f, 0.22f, 0.10f ) * rim
				+ float3( 1.0f, 0.95f, 0.78f ) * sweep;
			OutColor.rgb += hoverTint * a;
			OutColor *= Color;
			return OutColor;
		}
	]]

	MainCode PixelShaderDown
	[[
		float4 main( VS_OUTPUT v ) : PDX_COLOR
		{
			float2 uv = v.vTexCoord;
			// Crisp heavy brass-seal press compression + center impact flash inside locked quad
			float2 pressUv = ( uv - float2( 0.5f, 0.5f ) ) * 1.058f + float2( 0.5f, 0.5f ) - float2( 0.008f, 0.036f );
			float inside = step( 0.0f, pressUv.x ) * step( pressUv.x, 1.0f ) * step( 0.0f, pressUv.y ) * step( pressUv.y, 1.0f );
			float4 OutColor = tex2D( MapTexture, saturate( pressUv ) );
			float a = OutColor.a;

			float topInset = 1.0f - smoothstep( 0.0f, 0.36f, uv.y );
			float leftInset = 1.0f - smoothstep( 0.0f, 0.08f, uv.x );
			float botBounce = smoothstep( 0.72f, 0.98f, uv.y ) * 0.13f;
			float rightBounce = smoothstep( 0.92f, 0.99f, uv.x ) * 0.08f;
			float rimShade = 1.0f - saturate( topInset * 0.30f + leftInset * 0.16f );

			// Warm champagne impact burst radiating from center on press
			float2 dc = ( uv - float2( 0.5f, 0.5f ) ) * float2( 1.6f, 2.4f );
			float burst = exp( -( dc.x * dc.x + dc.y * dc.y ) * 2.2f ) * 0.15f;

			float3 pressed = OutColor.rgb * float3( 0.81f, 0.77f, 0.74f ) * rimShade
				+ float3( 1.0f, 0.93f, 0.74f ) * ( botBounce + rightBounce + burst ) * a;
			OutColor.rgb = lerp( float3( 0.08f, 0.05f, 0.03f ), pressed, inside );
			OutColor.a = lerp( a * 0.76f, a, inside );
			OutColor *= Color;
			return OutColor;
		}
	]]

	MainCode PixelShaderDisable
	[[
		float4 main( VS_OUTPUT v ) : PDX_COLOR
		{
			float4 OutColor = tex2D( MapTexture, v.vTexCoord );
			float grey = dot( OutColor.rgb, float3( 0.299f, 0.587f, 0.114f ) );
			float3 warmGrey = float3( grey * 0.84f, grey * 0.81f, grey * 0.78f );
			OutColor.rgb = lerp( OutColor.rgb, warmGrey, 0.76f );
			OutColor.a *= 0.85f;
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
