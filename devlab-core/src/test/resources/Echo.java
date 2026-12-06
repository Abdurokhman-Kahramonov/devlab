/** Test helper for ProcessCommandRunnerTest: prints what it reads from stdin. */
class Echo {
  public static void main(String[] args) throws Exception {
    System.out.print(new String(System.in.readAllBytes(), "UTF-8"));
  }
}
