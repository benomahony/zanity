package main
import "os"
func generate() {
_ = os.WriteFile("assets/go.svg", []byte("<svg/>"), 0644)
_ = os.WriteFile("assets/linked-go.svg", []byte("<svg/>"), 0644)
}
