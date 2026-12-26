package com.jiumi.inventory

import androidx.core.content.FileProvider

/**
 * Dedicated FileProvider subclass scoped strictly to verified APK updates so
 * Android manifest merging never collides with plugin FileProviders (e.g.
 * `open_filex` or `share_plus`).
 */
class UpdateApkFileProvider : FileProvider()
