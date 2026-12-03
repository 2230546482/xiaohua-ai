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
	MainCode PixelShader
	[[
		float evalBolt( float2 uv, float baseX, float slope, float seedY, float widthScale, float dropHead )
		{
			float y = uv.y;
			float nLow  = tex2D( MapTexture, float2( y * 1.65f + seedY, seedY * 0.73f ) ).r - 0.5f;
			float nMid  = tex2D( MapTexture, float2( y * 5.20f + seedY * 1.9f, seedY * 1.41f ) ).g - 0.5f;
			float nHigh = tex2D( MapTexture, float2( y * 14.0f + seedY * 3.1f, seedY * 2.17f ) ).b - 0.5f;

			float pathX = baseX + slope * ( y - 0.5f ) + nLow * 0.16f + nMid * 0.065f + nHigh * 0.022f;
			float d = abs( uv.x - pathX );

			float core = exp( -d * ( 135.0f / widthScale ) );
			float glow = exp( -d * ( 20.0f / widthScale ) ) * 0.65f;

			// Secondary organic fork branching off around upper-mid screen
			float forkStart = 0.22f + seedY * 0.25f;
			float forkDir = ( seedY < 0.5f ) ? -0.32f : 0.32f;
			float forkX = pathX + forkDir * max( 0.0f, y - forkStart ) + nHigh * 0.03f;
			float df = abs( uv.x - forkX );
			float forkMask = smoothstep( forkStart, forkStart + 0.03f, y ) * ( 1.0f - smoothstep( forkStart + 0.28f, forkStart + 0.42f, y ) );
			float forkBolt = ( exp( -df * 180.0f ) * 0.85f + exp( -df * 30.0f ) * 0.35f ) * forkMask;

			float dropMask = 1.0f - smoothstep( dropHead - 0.06f, dropHead + 0.04f, y );
			float vFade = smoothstep( 0.0f, 0.04f, y ) * ( 1.0f - smoothstep( 0.84f, 1.0f, y ) );
			return saturate( core + glow + forkBolt ) * dropMask * vFade;
		}

		float4 main( VS_OUTPUT v ) : PDX_COLOR
		{
			float t = v.vAnimData.z;
			if ( t >= 0.94f )
			{
				return float4( 0.0f, 0.0f, 0.0f, 0.0f );
			}

			float2 uv = saturate( v.vAnimData.xy );
			float dropHead = saturate( t * 9.5f );

			float strike1 = exp( -t * 5.8f );
			float strike2 = exp( -pow( ( t - 0.26f ) * 11.0f, 2.0f ) ) * 0.92f;
			float tailFade = 1.0f - smoothstep( 0.66f, 0.92f, t );
			float boltEnv = saturate( strike1 + strike2 ) * tailFade;

			float flash1 = exp( -t * 11.0f ) * 0.52f;
			float flash2 = exp( -pow( ( t - 0.26f ) * 18.0f, 2.0f ) ) * 0.24f;
			float flashEnv = ( flash1 + flash2 ) * ( 1.0f - smoothstep( 0.48f, 0.72f, t ) );

			float bMain  = evalBolt( uv, 0.50f,  0.04f, 0.17f, 1.35f, dropHead );
			float bLeft  = evalBolt( uv, 0.22f, -0.08f, 0.48f, 1.00f, saturate( t * 8.5f - 0.05f ) );
			float bRight = evalBolt( uv, 0.78f,  0.08f, 0.81f, 1.00f, saturate( t * 8.5f - 0.08f ) );

			float3 goldBolt = lerp( float3( 1.00f, 0.72f, 0.14f ), float3( 1.00f, 0.99f, 0.90f ), saturate( bMain * 1.2f ) ) * bMain * 1.35f;
			float3 blueBolt = lerp( float3( 0.24f, 0.68f, 1.00f ), float3( 0.92f, 0.99f, 1.00f ), saturate( bLeft * 1.2f ) ) * bLeft * 1.15f;
			float3 redBolt  = lerp( float3( 1.00f, 0.42f, 0.12f ), float3( 1.00f, 0.97f, 0.86f ), saturate( bRight * 1.2f ) ) * bRight * 1.15f;

			float2 c = ( uv - float2( 0.5f, 0.26f ) ) * float2( 1.15f, 1.0f );
			float skyFlash = flashEnv * exp( -dot( c, c ) * 1.25f );
			float3 flashCol = float3( 1.00f, 0.90f, 0.58f ) * skyFlash;

			float3 outRGB = saturate( ( goldBolt + blueBolt + redBolt ) * boltEnv + flashCol );
			return float4( outRGB * Color.rgb, 1.0f );
		}
	]]
}

BlendState BlendState
{
	BlendEnable = yes
	SourceBlend = "ONE"
	DestBlend = "ONE"
}

Effect Up      { VertexShader = "VertexShader"  PixelShader = "PixelShader"  BlendState = "BlendState" }
Effect Down    { VertexShader = "VertexShader"  PixelShader = "PixelShader"  BlendState = "BlendState" }
Effect Disable { VertexShader = "VertexShader"  PixelShader = "PixelShader"  BlendState = "BlendState" }
Effect Over    { VertexShader = "VertexShader"  PixelShader = "PixelShader"  BlendState = "BlendState" }
