shader_type spatial;
render_mode unshaded;

void fragment(){
	vec2 local = fract(UV);
	float seam = min(min(local.x,local.y),min(1.0-local.x,1.0-local.y));
	float checker = mod(floor(UV.x)+floor(UV.y),2.0);
	vec3 base = mix(vec3(.07,.22,.31),vec3(.13,.39,.43),checker);
	vec3 gradient = vec3(UV2.x*.21,UV2.y*.23,.05);
	ALBEDO = mix(vec3(.98,.82,.52),base+gradient,smoothstep(.008,.032,seam));
}
