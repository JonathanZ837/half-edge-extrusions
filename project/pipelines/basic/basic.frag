#version 410 core

in vs{
	vec3 normal;
	vec3 FragPos;  
} fs_in;

out vec4 fragColor;

uniform vec3 uLightPos;  
uniform vec3 uViewPos;

void main()
{
	// Calculate ambient lighting
	float ambientStrength = 0.1;
	vec3 lightColor = vec3(1.0, 1.0, 1.0);
	vec3 ambient  = ambientStrength * lightColor;

	// Calculate diffuse lighting
	vec3 norm = normalize(fs_in.normal);
	vec3 lightDir = normalize(uLightPos - fs_in.FragPos);  
	float diff = max(dot(norm, lightDir), 0.0);
	vec3 diffuse = diff * lightColor;

	// Calculate specular lighting
	float specularStrength = 1.0;
	vec3 viewDir = normalize(uViewPos - fs_in.FragPos);
	vec3 reflectDir = reflect(-lightDir, norm);  
	float spec = pow(max(dot(viewDir, reflectDir), 0.0), 128);
	vec3 specular = specularStrength * spec * lightColor;  

	vec3 objectColor = vec3(fs_in.normal.x, fs_in.normal.y, fs_in.normal.z);

	vec3 result = (ambient + diffuse + specular) * objectColor;
	fragColor = vec4(result, 1.0f);
}
