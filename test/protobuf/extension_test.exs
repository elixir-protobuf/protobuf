defmodule Protobuf.ExtensionTest do
  use ExUnit.Case, async: true

  alias TestMsg.Ext

  doctest Protobuf.Extension

  test "extension persistent works" do
    assert Ext.PbExtension == :persistent_term.get({Protobuf.Extension, Ext.Foo1, 1047})
    assert Ext.PbExtension == :persistent_term.get({Protobuf.Extension, Ext.Foo1, 1048})
    assert Ext.PbExtension == :persistent_term.get({Protobuf.Extension, Ext.Foo1, 1049})
    assert Ext.PbExtension == :persistent_term.get({Protobuf.Extension, Ext.Foo2, 1047})
  end

  test "extension get/put work" do
    assert %{__pb_extensions__: %{{Ext.PbExtension, :foo} => "foo"}} =
             Ext.Foo1.put_extension(%{}, Ext.PbExtension, :foo, "foo")

    assert %{__pb_extensions__: %{{Ext.PbExtension, :bar} => "bar"}} =
             Ext.Foo2.put_extension(%{}, Ext.PbExtension, :bar, "bar")

    assert %{__pb_extensions__: %{{Ext.PbExtension, :"Parent.foo"} => "nested.foo"}} =
             Ext.Foo1.put_extension(%{}, Ext.PbExtension, :"Parent.foo", "nested.foo")
  end

  test "extension put not existed key" do
    assert_raise Protobuf.ExtensionNotFound, fn ->
      Ext.Foo1.put_extension(%{}, Ext.PbExtension, :not_exist, "foo")
    end
  end

  test "simple types work" do
    bin = <<186, 65, 3, 97, 98, 99>>
    msg = %Ext.Foo2{}
    msg = Ext.Foo2.put_extension(msg, Ext.PbExtension, :bar, "abc")
    assert bin == Ext.Foo2.encode(msg)

    msg = Ext.Foo2.decode(bin)
    assert %{__pb_extensions__: %{{Ext.PbExtension, :bar} => "abc"}} = msg
    assert "abc" == Ext.Foo2.get_extension(msg, Ext.PbExtension, :bar)
  end

  test "nested types work" do
    bin = <<186, 65, 5, 10, 3, 97, 98, 99>>
    msg = %Ext.Foo1{}
    ext_msg = %Ext.Options{a: "abc"}
    msg = Ext.Foo1.put_extension(msg, Ext.PbExtension, :foo, ext_msg)
    assert bin == Ext.Foo2.encode(msg)

    msg = Ext.Foo1.decode(bin)
    assert %{__pb_extensions__: %{{Ext.PbExtension, :foo} => %Ext.Options{a: "abc"}}} = msg
    assert %Ext.Options{a: "abc"} == Ext.Foo2.get_extension(msg, Ext.PbExtension, :foo)
  end

  test "enum types work" do
    bin = <<192, 65, 2>>
    msg = %Ext.Foo1{}
    msg = Ext.Foo1.put_extension(msg, Ext.PbExtension, :"Parent.foo", :B)
    assert bin == Ext.Foo1.encode(msg)

    msg = Ext.Foo1.decode(bin)
    assert %{__pb_extensions__: %{{Ext.PbExtension, :"Parent.foo"} => :B}} = msg
    assert :B == Ext.Foo1.get_extension(msg, Ext.PbExtension, :"Parent.foo")
  end

  describe "extensions with mismatched wire types" do
    test "scalar extension with mismatched wire type is kept as an unknown field" do
      # :bar (string, tag 1047) encoded as a varint
      bin = <<184, 65, 42>>
      msg = Ext.Foo2.decode(bin)

      assert Protobuf.get_unknown_fields(msg) == [{1047, 0, 42}]
      assert Ext.Foo2.get_extension(msg, Ext.PbExtension, :bar) == nil
      assert Ext.Foo2.encode(msg) == bin
      assert Ext.Foo2.decode(Ext.Foo2.encode(msg)) == msg
    end

    test "embedded extension with mismatched wire type is kept as an unknown field" do
      # :foo (embedded message, tag 1047) encoded as a varint
      bin = <<184, 65, 42>>
      msg = Ext.Foo1.decode(bin)

      assert Protobuf.get_unknown_fields(msg) == [{1047, 0, 42}]
      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :foo) == nil
      assert Ext.Foo1.encode(msg) == bin
      assert Ext.Foo1.decode(Ext.Foo1.encode(msg)) == msg
    end

    test "repeated extension with mismatched wire type is kept as an unknown field" do
      # :foo2 (repeated uint32, tag 1049) encoded as a fixed32
      bin = <<205, 65, 1, 2, 3, 4>>
      msg = Ext.Foo1.decode(bin)

      assert Protobuf.get_unknown_fields(msg) == [{1049, 5, <<1, 2, 3, 4>>}]
      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :foo2) == nil
      assert Ext.Foo1.encode(msg) == bin
      assert Ext.Foo1.decode(Ext.Foo1.encode(msg)) == msg
    end

    test "enum extension with mismatched wire type is kept as an unknown field" do
      # :"Parent.foo" (enum, tag 1048) encoded as a fixed32
      bin = <<197, 65, 1, 2, 3, 4>>
      msg = Ext.Foo1.decode(bin)

      assert Protobuf.get_unknown_fields(msg) == [{1048, 5, <<1, 2, 3, 4>>}]
      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :"Parent.foo") == nil
      assert Ext.Foo1.encode(msg) == bin
    end
  end

  describe "repeated extensions" do
    test "unpacked repeated uint32 extension preserves wire order" do
      bin = <<200, 65, 1, 200, 65, 2, 200, 65, 3>>
      msg = Ext.Foo1.decode(bin)

      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :foo2) == [1, 2, 3]
      assert Protobuf.get_unknown_fields(msg) == []

      encoded =
        %Ext.Foo1{}
        |> Ext.Foo1.put_extension(Ext.PbExtension, :foo2, [1, 2, 3])
        |> Ext.Foo1.encode()

      assert encoded == bin
      assert Ext.Foo1.decode(encoded) == msg
    end

    test "packed repeated uint32 extension decodes in wire order" do
      bin = <<202, 65, 3, 1, 2, 3>>
      msg = Ext.Foo1.decode(bin)

      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :foo2) == [1, 2, 3]
      assert Protobuf.get_unknown_fields(msg) == []

      # Re-encoding uses the schema's unpacked encoding, which decodes back to the same values.
      roundtripped = msg |> Ext.Foo1.encode() |> Ext.Foo1.decode()
      assert Ext.Foo1.get_extension(roundtripped, Ext.PbExtension, :foo2) == [1, 2, 3]
    end

    test "single-element packed varint extension decodes" do
      msg = Ext.Foo1.decode(<<202, 65, 1, 42>>)
      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :foo2) == [42]
      assert Protobuf.get_unknown_fields(msg) == []
    end

    test "single-element packed fixed32 extension decodes instead of becoming unknown" do
      bin = <<210, 65, 4, 42, 0, 0, 0>>
      msg = Ext.Foo1.decode(bin)

      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :foo_fixed32) == [42]
      assert Protobuf.get_unknown_fields(msg) == []

      encoded =
        %Ext.Foo1{}
        |> Ext.Foo1.put_extension(Ext.PbExtension, :foo_fixed32, [42])
        |> Ext.Foo1.encode()

      assert encoded == bin
      assert Ext.Foo1.decode(encoded) == msg

      unpacked_msg = Ext.Foo1.decode(<<213, 65, 42, 0, 0, 0>>)
      assert Ext.Foo1.get_extension(unpacked_msg, Ext.PbExtension, :foo_fixed32) == [42]
    end

    test "multi-element packed fixed32 and fixed64 extensions decode in wire order" do
      fixed32_bin = <<210, 65, 8, 1, 0, 0, 0, 2, 0, 0, 0>>
      msg = Ext.Foo1.decode(fixed32_bin)

      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :foo_fixed32) == [1, 2]
      assert Ext.Foo1.encode(msg) == fixed32_bin

      fixed64_bin = <<218, 65, 16, 1, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0>>
      msg = Ext.Foo1.decode(fixed64_bin)

      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :foo_fixed64) == [1, 2]
      assert Ext.Foo1.encode(msg) == fixed64_bin
    end

    test "packed, unpacked, and mismatched occurrences on one extension tag" do
      # unpacked :foo2 = 1, packed :foo2 = [2, 3], mismatched fixed32, unpacked :foo2 = 4
      bin = <<200, 65, 1, 202, 65, 2, 2, 3, 205, 65, 9, 0, 0, 0, 200, 65, 4>>
      msg = Ext.Foo1.decode(bin)

      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :foo2) == [1, 2, 3, 4]
      assert Protobuf.get_unknown_fields(msg) == [{1049, 5, <<9, 0, 0, 0>>}]

      roundtripped = msg |> Ext.Foo1.encode() |> Ext.Foo1.decode()
      assert Ext.Foo1.get_extension(roundtripped, Ext.PbExtension, :foo2) == [1, 2, 3, 4]
      assert Protobuf.get_unknown_fields(roundtripped) == [{1049, 5, <<9, 0, 0, 0>>}]
    end
  end
end
