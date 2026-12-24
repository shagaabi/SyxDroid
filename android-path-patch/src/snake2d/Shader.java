package snake2d;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import org.lwjgl.opengl.GL20;

final class Shader {
    protected int programID;
    private int vertexShaderID;
    private int fragmentShaderID;
    private int geometryShaderID = -1;
    final boolean isInstancedSprite;

    public Shader(double width, double height, String vertexName, String geometryName, String fragmentName) {
        programID = GL20.glCreateProgram();
        this.isInstancedSprite = "SpritePoint".equals(vertexName) && geometryName == null;

        if (this.isInstancedSprite) {
            String instVert = "#version 320 es\n"
                + "precision highp float;\n"
                + "precision highp int;\n"
                + "const vec2 screen = vec2(" + (2f / width) + ", " + (-2f / height) + ");\n"
                + "const vec2 trans = vec2(-1.0, 1.0);\n"
                + "layout(location = 0) in vec2 in_position1;\n"
                + "layout(location = 1) in vec2 in_position2;\n"
                + "layout(location = 2) in uvec2 in_texCoo1;\n"
                + "layout(location = 3) in uvec2 in_texCoo2;\n"
                + "layout(location = 4) in uvec2 in_texCooWidth;\n"
                + "layout(location = 5) in vec4 in_color;\n"
                + "out vec2 vTexCoo;\n"
                + "out vec2 vTexCoo2;\n"
                + "out vec4 vColor;\n"
                + "flat out int vSameTex;\n"
                + "void main() {\n"
                + "    float cx = float(gl_VertexID & 1);\n"
                + "    float cy = float((gl_VertexID >> 1) & 1);\n"
                + "    vec2 pos = vec2(cx == 0.0 ? in_position1.x : in_position2.x, cy == 0.0 ? in_position1.y : in_position2.y);\n"
                + "    vec2 w = vec2(in_texCooWidth);\n"
                + "    vTexCoo = vec2(in_texCoo1) + vec2(w.x * cx, w.y * cy);\n"
                + "    vTexCoo2 = vec2(in_texCoo2) + vec2(w.x * cx, w.y * cy);\n"
                + "    vColor = vec4(in_color.xyz * 2.0, in_color.w);\n"
                + "    vSameTex = (in_texCoo1.x == in_texCoo2.x && in_texCoo1.y == in_texCoo2.y) ? 1 : 0;\n"
                + "    gl_Position = vec4((pos * screen) + trans, 0.0, 1.0);\n"
                + "}\n";
            vertexShaderID = compileRawShader(instVert, programID, 35633, "SpritePoint_inst_v");

            if ("SpritePoint".equals(fragmentName)) {
                String instFrag = "#version 320 es\n"
                    + "precision highp float;\n"
                    + "precision highp int;\n"
                    + "precision highp sampler2D;\n"
                    + "in vec2 vTexCoo;\n"
                    + "in vec2 vTexCoo2;\n"
                    + "in vec4 vColor;\n"
                    + "flat in int vSameTex;\n"
                    + "uniform highp sampler2D sampler1;\n"
                    + "uniform highp sampler2D sampler2;\n"
                    + "layout(location = 0) out vec4 out_diffuse;\n"
                    + "layout(location = 1) out vec4 out_normal;\n"
                    + "void main() {\n"
                    + "    vec4 tex1 = texelFetch(sampler1, ivec2(vTexCoo), 0);\n"
                    + "    if (tex1.w == 0.0) { discard; }\n"
                    + "    vec4 tex2 = (vSameTex == 1) ? tex1 : texelFetch(sampler1, ivec2(vTexCoo2), 0);\n"
                    + "    out_diffuse = tex2 * vColor;\n"
                    + "    out_diffuse.w *= tex1.w;\n"
                    + "    if (out_diffuse.w == 0.0) { discard; }\n"
                    + "    if (vColor.w < 1.0) { out_normal = vec4(0.0); }\n"
                    + "    else { out_normal = texelFetch(sampler2, ivec2(vTexCoo2), 0); }\n"
                    + "}\n";
                fragmentShaderID = compileRawShader(instFrag, programID, 35632, "SpritePoint_inst_f");
            } else {
                String fragment = getFile(fragmentName, "f");
                fragmentShaderID = attachShader(fragment, programID, 35632, fragmentName + "_f", false);
            }
        } else {
            String vertex = getFile(vertexName, "v");
            vertex = vertex.replace("SCREEN_X", "" + (2f / width));
            vertex = vertex.replace("SCREEN_Y", "" + (-2f / height));

            vertexShaderID = attachShader(vertex, programID, 35633, vertexName + "_v", geometryName != null);

            String fragment = getFile(fragmentName, "f");
            fragmentShaderID = attachShader(fragment, programID, 35632, fragmentName + "_f", geometryName != null);

            if (geometryName != null) {
                String geometry = getFile(geometryName, "g");
                geometryShaderID = attachShader(geometry, programID, 36313, geometryName + "_g", true);
            }
        }

        link(vertexName);
        bind();
        if ("Shadow".equals(vertexName)) {
            if (GL20.shadowProg1 == -1) GL20.shadowProg1 = programID;
            else GL20.shadowProg2 = programID;
        } else if ("Displace".equals(vertexName)) {
            GL20.displaceProg = programID;
        }
        int modeOverride = Integer.getInteger("syx.rendermode", 1);
        GL20.skipShadows = false;
        GL20.skipDisplace = false;
        Printer.ln("SHADER COMPILED: " + vertexName + (isInstancedSprite ? " [INSTANCED]" : "") + " (" + fragmentName + ") -> prog " + programID);
    }

    public static String getFile(String name, String append) {
        String resName = name + "_" + append + ".txt";
        try (InputStream fis = Shader.class.getResourceAsStream(resName)) {
            if (fis == null) {
                throw new RuntimeException("Shader resource not found: " + resName);
            }
            ByteArrayOutputStream bos = new ByteArrayOutputStream();
            byte[] buf = new byte[4096];
            int r;
            while ((r = fis.read(buf)) != -1) {
                bos.write(buf, 0, r);
            }
            return new String(bos.toByteArray(), StandardCharsets.UTF_8);
        } catch (Exception e) {
            throw new RuntimeException("Failed reading shader " + resName, e);
        }
    }

    private static String translateToGLES32(String s, int type, String shaderLabel, boolean hasGeo) {
        s = s.replace("\r\n", "\n");
        s = s.replace("#version 330 core", "");
        s = s.replace("#version 330", "");

        s = s.replace("sampler2DRect", "sampler2D");
        s = s.replaceAll("texture\\s*\\(\\s*sampler1\\s*,", "syxRectTex(sampler1,");
        s = s.replaceAll("texture\\s*\\(\\s*sampler2\\s*,", "syxRectTex(sampler2,");
        s = s.replaceAll("texture\\s*\\(\\s*u_texture\\s*,", "syxRectTex(u_texture,");
        s = s.replaceAll("texture\\s*\\(\\s*samp\\s*,", "syxRectTex(samp,");

        s = s.replace("texCoord_i.x - int(texCoord_i.x)", "fract(texCoord_i.x)");
        s = s.replace("texCoord_i.y - int(texCoord_i.y)", "fract(texCoord_i.y)");
        s = s.replace("vec2(1, 0)", "vec2(1.0, 0.0)");
        s = s.replace("vec2(0, 1)", "vec2(0.0, 1.0)");
        s = s.replace("vec2(1 , 1)", "vec2(1.0, 1.0)");

        s = s.replace("vTexCoo = in_texCoo;", "vTexCoo = vec2(in_texCoo);");
        s = s.replace("vTexCoo2 = in_texCoo2;", "vTexCoo2 = vec2(in_texCoo2);");
        s = s.replace("gTexCoo = in_texCoo;", "gTexCoo = vec2(in_texCoo);");
        s = s.replace("gTexCoo1 = in_texCoo1;", "gTexCoo1 = vec2(in_texCoo1);");
        s = s.replace("gTexCoo2 = in_texCoo2;", "gTexCoo2 = vec2(in_texCoo2);");
        s = s.replace("gTexCooWidth = in_texCooWidth;", "gTexCooWidth = vec2(in_texCooWidth);");

        s = s.replace(", 0);", ", 0.0);");
        s = s.replace("sqrt(2)", "sqrt(2.0)");
        s = s.replace("*screen/2;", "*screen/2.0;");
        s = s.replace("/2;", "/2.0;");
        s = s.replace("if (ww == 0)", "if (ww == 0.0)");
        s = s.replace("if (fragColor.w == 0)", "if (fragColor.w == 0.0)");
        s = s.replace("if (out_diffuse.w == 0)", "if (out_diffuse.w == 0.0)");
        s = s.replace("if (vColor.w < 1)", "if (vColor.w < 1.0)");
        s = s.replace("- vD) <= 0){discard;}", "- vD) <= 0.0){discard;} out_diffuse = vec4(0.0);");
        s = s.replace("fragColor.rgb =", "fragColor.a = 1.0; fragColor.rgb =");
        s = s.replaceAll("(uniform\\s+\\w+\\s+\\w+)\\s*=[^;]+;", "$1;");

        if (type == 35633 && !hasGeo && s.contains("gl_Position")) {
            String ptSize = shaderLabel.contains("Particle_texture") ? "1.0" : "4.0";
            s = s.replace("gl_Position", "gl_PointSize = " + ptSize + ";\ngl_Position");
        }

        String header = "#version 320 es\n"
            + "precision highp float;\n"
            + "precision highp int;\n"
            + "precision highp sampler2D;\n"
            + "vec4 syxRectTex(highp sampler2D s, vec2 c) { return texelFetch(s, ivec2(c), 0); }\n"
            + "vec4 syxRectTex(highp sampler2D s, ivec2 c) { return texelFetch(s, c, 0); }\n";
        return header + s;
    }

    private static int compileRawShader(String glesSource, int programID, int type, String label) {
        int id = GL20.glCreateShader(type);
        if (id == 0) {
            throw new RuntimeException("glCreateShader failed for " + label);
        }
        GL20.glShaderSource(id, glesSource);
        GL20.glCompileShader(id);
        if (GL20.glGetShaderi(id, 35713) == 0) {
            throw new RuntimeException("Error compiling shader [" + label + "]:\n"
                + GL20.glGetShaderInfoLog(id, 4096) + "\n--- GLES SOURCE ---\n" + glesSource);
        }
        GL20.glAttachShader(programID, id);
        return id;
    }

    private static int attachShader(String source, int programID, int type, String label, boolean hasGeo) {
        return compileRawShader(translateToGLES32(source, type, label, hasGeo), programID, type, label);
    }

    private void link(String label) {
        GL20.glLinkProgram(programID);
        if (GL20.glGetProgrami(programID, 35714) == 0) {
            throw new RuntimeException("Unable to link shader program [" + label + "]");
        }
    }

    public void bind() { GL20.glUseProgram(programID); }
    protected void bindAttribute(int possition, String name) { GL20.glBindAttribLocation(programID, possition, name); }
    public void unbind() { GL20.glUseProgram(0); }

    public void dis() {
        unbind();
        GL20.glDetachShader(programID, vertexShaderID);
        GL20.glDetachShader(programID, fragmentShaderID);
        if (geometryShaderID != -1) GL20.glDetachShader(programID, geometryShaderID);
        GL20.glDeleteShader(vertexShaderID);
        GL20.glDeleteShader(fragmentShaderID);
        if (geometryShaderID != -1) GL20.glDeleteShader(geometryShaderID);
        GL20.glDeleteProgram(programID);
    }

    public int getID() { return programID; }

    public int getUniformLocation(String name) throws RuntimeException {
        int id = GL20.glGetUniformLocation(programID, name);
        if (id == -1) {
            throw new RuntimeException("not able to find shader uniform: " + name);
        }
        return id;
    }

    public String getScreenVec(float width, float height) {
        float w = 2f / width;
        float h = -2f / height;
        return "const vec2 screen = vec2(" + w + "," + h + ");\n";
    }

    protected void setUniform2f(int loc, float a, float b) { GL20.glUniform2f(loc, a, b); }
    protected void setUniform(int loc, float a) { GL20.glUniform1f(loc, a); }
    protected void setUniform(int loc, float a, float b, float c) { GL20.glUniform3f(loc, a, b, c); }
    public void setUniform1i(String name, int a) { GL20.glUniform1i(getUniformLocation(name), a); }
}
