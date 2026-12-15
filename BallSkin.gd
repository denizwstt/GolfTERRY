class_name BallSkin
extends Resource

@export var id: String = "classic"
@export var display_name: String = "Klasik"
@export var price: int = 0
@export var material: Material
@export var mesh_override: Mesh # İsteğe bağlı özel 3D model
@export var hat_scene: PackedScene # Şapka/aksesuar sahnesi
@export var trail_color: Color = Color(1, 1, 1, 0.5)
@export var trail_enabled: bool = true
