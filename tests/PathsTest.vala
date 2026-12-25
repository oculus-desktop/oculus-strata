int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/paths/inside-home", () => {
        assert_cmpstr (Strata.Paths.inside ("/home/a/Documents/x", "/home/a"), CompareOperator.EQ, "Documents/x");
        assert_cmpstr (Strata.Paths.inside ("/var/home/a/x", "/home/a"), CompareOperator.EQ, "x");
        assert_cmpstr (Strata.Paths.inside ("/home/a/x", "/var/home/a"), CompareOperator.EQ, "x");
        assert_cmpstr (Strata.Paths.inside ("/home/a", "/home/a"), CompareOperator.EQ, "");
        assert_cmpstr (Strata.Paths.inside ("/home/ab/x", "/home/a"), CompareOperator.EQ, "");
        assert_cmpstr (Strata.Paths.inside ("/etc/passwd", "/home/a"), CompareOperator.EQ, "");
    });
    return Test.run ();
}
