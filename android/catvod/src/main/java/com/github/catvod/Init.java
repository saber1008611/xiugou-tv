package com.github.catvod;

import android.content.Context;

/**
 * Compatibility bridge for legacy JAR spiders compiled against FongMiTV 5.x
 * `com.github.catvod.Init`. Delegates directly to FongMiTV v5.9.8 `Runtime`.
 */
public class Init {
    public static void set(Context context) {
        Runtime.set(context);
    }

    public static Context context() {
        return Runtime.context();
    }
}
