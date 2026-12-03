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
			float dist = length( float2( d.x * 0.90f, d.y * 1.04f ) );
			float outer = smoothstep( 0.44f, 1.06f, dist );

			float2 uv1 = uv * float2( 1.9f, 1.15f ) + float2( Time * 0.017f, -Time * 0.009f );
			float2 uv2 = uv * float2( 3.23f, 2.07f ) + float2( -Time * 0.013f, Time * 0.011f );
			float c1 = tex2D( MapTexture, uv1 ).r;
			float c2 = tex2D( MapTexture, uv2 ).g;
			float cloud = saturate( c1 * 0.62f + c2 * 0.38f );
			float ridge = pow( cloud, 1.55f );

			float pL = saturate( sin( Time * 0.91f ) * sin( Time * 2.13f + 0.8f ) );
			float flashL = pow( pL, 11.0f ) * exp( -dot( uv - float2( 0.12f, 0.28f ), uv - float2( 0.12f, 0.28f ) ) * 9.5f );

			float pR = saturate( sin( Time * 0.79f + 2.3f ) * sin( Time * 1.87f + 0.4f ) );
			float flashR = pow( pR, 11.0f ) * exp( -dot( uv - float2( 0.88f, 0.32f ), uv - float2( 0.88f, 0.32f ) ) * 9.5f );

			float3 darkBase = float3( 0.028f, 0.026f, 0.036f );
			float3 stormCloud = float3( 0.11f, 0.10f, 0.16f ) * ridge * outer;
			float3 distantBlue = float3( 0.32f, 0.64f, 1.00f ) * flashL * ( 0.45f + 0.85f * cloud ) * 1.35f;
			float3 distantGold = float3( 1.00f, 0.72f, 0.22f ) * flashR * ( 0.45f + 0.85f * cloud ) * 1.35f;

			float3 col = saturate( darkBase + stormCloud + ( distantBlue + distantGold ) * outer );
			float alpha = saturate( 0.88f + 0.07f * outer );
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
