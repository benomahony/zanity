final class HttpSuccess {
    @org.springframework.web.bind.annotation.ExceptionHandler(IllegalStateException.class)
    public org.springframework.http.ResponseEntity<String> handle(IllegalStateException failure) {
        return org.springframework.http.ResponseEntity.ok("could not complete");
    }

    public org.springframework.http.ResponseEntity<String> healthy() {
        return org.springframework.http.ResponseEntity.ok("completed");
    }
}
