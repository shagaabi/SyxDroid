package script;

import java.net.URL;
import java.net.URLClassLoader;

public class SyxScriptClassLoader extends URLClassLoader {
    public SyxScriptClassLoader() {
        super(new URL[0], SyxScriptClassLoader.class.getClassLoader());
    }

    public SyxScriptClassLoader(URL[] urls) {
        super(urls, SyxScriptClassLoader.class.getClassLoader());
    }

    public SyxScriptClassLoader(URL[] urls, ClassLoader parent) {
        super(urls, SyxScriptClassLoader.class.getClassLoader());
    }

    public static SyxScriptClassLoader newInstance(URL[] urls) {
        return new SyxScriptClassLoader(urls);
    }

    public static SyxScriptClassLoader newInstance(URL[] urls, ClassLoader parent) {
        return new SyxScriptClassLoader(urls);
    }

    @Override
    public Class<?> loadClass(String name) throws ClassNotFoundException {
        return SyxScriptClassLoader.class.getClassLoader().loadClass(name);
    }

    @Override
    protected Class<?> loadClass(String name, boolean resolve) throws ClassNotFoundException {
        return SyxScriptClassLoader.class.getClassLoader().loadClass(name);
    }
}
