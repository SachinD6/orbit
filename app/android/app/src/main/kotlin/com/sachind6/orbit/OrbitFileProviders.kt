package com.sachind6.orbit

import androidx.core.content.FileProvider

// Android keys local content providers by class name, so each FileProvider
// authority needs its own subclass or the second one fails to publish.
class UpdateFileProvider : FileProvider()

class OutboundFileProvider : FileProvider()
