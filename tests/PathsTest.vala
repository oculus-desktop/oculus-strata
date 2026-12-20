int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/paths/inside-home", () => {
        assert (Strata.Paths.inside ("/home/a/Documents/x", "/home/a") == "Documents/x");
        assert (Strata.Paths.inside ("/var/home/a/x", "/home/a") == "x");
        assert (Strata.Paths.inside ("/home/a/x", "/var/home/a") == "x");
        assert (Strata.Paths.inside ("/home/a", "/home/a") == "");
        assert (Strata.Paths.inside ("/home/ab/x", "/home/a") == "");
        assert (Strata.Paths.inside ("/etc/passwd", "/home/a") == "");
    });
    return Test.run ();
}
