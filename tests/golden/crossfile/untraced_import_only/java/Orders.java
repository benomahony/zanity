class Orders {
    @GetMapping("/orders/{id}")
    String order(String id) {
        return id;
    }
}
