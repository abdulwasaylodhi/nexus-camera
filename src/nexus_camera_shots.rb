require 'sketchup.rb'
require 'extensions.rb'

module NexusCameraShots
  unless file_loaded?(__FILE__)
    ext = SketchupExtension.new(
      'Nexus Camera',
      File.join(File.dirname(__FILE__), 'nexus_camera_shots', 'main.rb')
    )
    ext.description = 'Cinematic camera moves for SketchUp. Creates smooth orbits, ' \
                      'locked match cuts and A-to-B fly-throughs as scenes, ready to ' \
                      'export as an animation. Includes a persistent panel, a visible camera rig with a live ' \
                      'framing guide, and a through-the-lens preview.'
    ext.version   = '3.2.0'
    ext.copyright = '2026'
    ext.creator   = 'Abdul Wasay'
    Sketchup.register_extension(ext, true)
    file_loaded(__FILE__)
  end
end
