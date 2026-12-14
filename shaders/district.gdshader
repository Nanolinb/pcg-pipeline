shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 paint : source_color;
uniform float wear;
uniform sampler2D noise_map : repeat_enable, filter_linear_mipmap;
uniform bool facade;
varying vec3 world;
varying vec3 normal_ws;

void vertex(){
	world = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	normal_ws = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment(){
	vec2 p = world.xz;
	if (abs(normal_ws.y) < .7) {
		p = vec2(world.x + world.z,world.y);
	}
	float blot = texture(noise_map,p*.055).r;
	float stain = texture(noise_map,p*vec2(.34,.044)).r;
	float grit = texture(noise_map,p*.58).r;
	float dust = smoothstep(.32,.71,blot*.55+stain*.30+grit*.15);
	vec3 c = paint.rgb * (.88 + .10*(grit-.5) - wear*.19*dust);
	if (facade && abs(normal_ws.y) < .7){
		float course = mod(p.y,3.2);
		float foot = 1.0-smoothstep(.15,1.25,p.y+.5*stain);
		float chips = 1.-smoothstep(.3,.39,grit*.33+blot*.67);
		c *= 1.0 - (.37*foot + .21*chips + .15*exp(-course*6.))*wear;
		c = mix(c,paint.rgb*.39,1.-smoothstep(.74,.79,p.y+.1*grit));
	}
	ALBEDO = c;
	ROUGHNESS = .84;
}
