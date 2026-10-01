shader_type canvas_item;

uniform sampler2D grid_tex : hint_default_black, filter_nearest;
uniform vec2 map_size = vec2(1.0, 1.0);
uniform vec2 rect_origin = vec2(0.0, 0.0);
uniform vec2 tile_size = vec2(16.0, 16.0);
uniform float max_distance = 4.0;

varying vec2 v_local_pos;

void vertex() {
    v_local_pos = VERTEX;
}

void fragment() {
    vec4 tex_color = texture(TEXTURE, UV);
    float brightness = 1.0;

    ivec2 i_map_size = ivec2(map_size);
    ivec2 i_rect_origin = ivec2(rect_origin);

    if (tile_size.x > 0.0 && tile_size.y > 0.0 && i_map_size.x > 0 && i_map_size.y > 0) {
        // Calculate the exact integer tile coordinate on the layer
        ivec2 current_tile = ivec2(floor(v_local_pos / tile_size));
        ivec2 current_rel = current_tile - i_rect_origin;

        // Strict bounds check: only compute if tile is inside used_rect
        if (current_rel.x >= 0 && current_rel.x < i_map_size.x && current_rel.y >= 0 && current_rel.y < i_map_size.y) {
            // Fetch direct pixel integer without UV wrapping
            float current_is_solid = texelFetch(grid_tex, current_rel, 0).r;

            if (current_is_solid >= 0.5) {
                float min_dist = max_distance;
                int search_radius = int(ceil(max_distance));

                for (int x = -search_radius; x <= search_radius; x++) {
                    for (int y = -search_radius; y <= search_radius; y++) {
                        ivec2 sample_rel = current_rel + ivec2(x, y);

                        // Neighbor is outside map bounds -> treat as open air
                        if (sample_rel.x < 0 || sample_rel.x >= i_map_size.x || sample_rel.y < 0 || sample_rel.y >= i_map_size.y) {
                            float dist = length(vec2(float(x), float(y)));
                            min_dist = min(min_dist, dist);
                        } else {
                            // Direct integer pixel lookup for neighbor tile
                            float is_solid = texelFetch(grid_tex, sample_rel, 0).r;
                            if (is_solid < 0.5) {
                                float dist = length(vec2(float(x), float(y)));
                                min_dist = min(min_dist, dist);
                            }
                        }
                    }
                }

                brightness = clamp(min_dist / max_distance, 0.0, 1.0);
                brightness = 1.0 - brightness;
            }
        }
    }

    COLOR = vec4(tex_color.rgb * brightness, tex_color.a);
}