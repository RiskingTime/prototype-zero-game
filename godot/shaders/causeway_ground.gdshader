shader_type spatial;
render_mode unshaded;
uniform sampler2D shore_map : filter_linear, repeat_disable;
uniform vec2 map_size;
uniform float margin;
varying vec2 world_xz;

float hash(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(.1031,.1030,.0973));
    q += dot(q,q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
float noise2(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y);
}
void vertex() {
    world_xz = (MODEL_MATRIX * vec4(VERTEX,1.)).xz;
}
void fragment() {
    vec2 p = floor(world_xz * 52.) / 52.;
    float broad = noise2(p * .33);
    float grain = noise2(p * 7.);
    float detail = hash(floor(p * 34.));
    // Encoded signed shore distance in cells. Small surface irregularities leave
    // playable cell centres safely on land, including on the narrow fork.
    vec2 shore_uv = (p + .5 * map_size + margin) / (map_size + 2. * margin);
    float bank = (texture(shore_map, shore_uv).r - .5) * 8. + (grain-.5)*.11;
    vec3 water = mix(vec3(.105,.195,.205), vec3(.22,.34,.32), broad);
    water += .035 * (grain-.5);
    float wave = sin(p.y * 33. + p.x * 12. + noise2(p*2.)*7. + TIME*.85);
    water += vec3(.09,.105,.078) * smoothstep(.80,1.,wave) * smoothstep(.45,.79,noise2(p*vec2(2.,5.)));
    // Dark foundation, damp silt and a narrow mossy lip along the water.
    vec3 edge = mix(vec3(.16,.17,.14),vec3(.39,.39,.24),grain);
    water = mix(water,water*.64,smoothstep(-.45,-.08,bank));
    vec3 ground = mix(water,edge,smoothstep(-.14,-.08,bank));

    // Stone courses cross tactical cell boundaries and follow the road's axis.
    vec2 road = vec2(dot(p,vec2(.84,.54)),dot(p,vec2(-.54,.84)));
    vec2 mortar_uv = road*vec2(1.22,2.25) + (grain-.5)*.105;
    mortar_uv.x += .49 * mod(floor(mortar_uv.y),2.);
    vec2 block = floor(mortar_uv);
    vec2 bevel = .5 - abs(fract(mortar_uv)-.5);
    float joint = min(bevel.x,bevel.y*.67);
    vec3 stone = mix(vec3(.44,.415,.335),vec3(.64,.605,.495),hash(block));
    stone += (grain-.5)*.09 + (detail-.5)*.045;
    float moss = smoothstep(.49,.78,broad*.68 + grain*.32);
    stone = mix(stone,vec3(.32,.365,.24),moss*.60);
    float laid = smoothstep(.014,.040,joint);
    vec3 roadbed = mix(vec3(.335,.325,.255),stone,laid);
    float worn = smoothstep(.40,.73,noise2(road*vec2(.29,.8))*.7+grain*.3);
    roadbed = mix(roadbed,vec3(.52,.46,.35)+(grain-.5)*.11,worn*.78);
    ground = mix(ground,roadbed,smoothstep(.01,.16,bank));
    ALBEDO = ground;
}
